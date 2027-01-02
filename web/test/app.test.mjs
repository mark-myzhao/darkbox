// End-to-end tests of the built app in Chromium emulating an iPhone.
// Usage: npm test (in web/). Photos are generated, never real ones.
import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import { after, before, test } from 'node:test';
import { createReadStream, existsSync, readFileSync } from 'node:fs';
import { createServer } from 'node:http';
import { createRequire } from 'node:module';
import { extname, join } from 'node:path';

const { chromium, devices } = createRequire(import.meta.url)('playwright');
const { defaultBrowserType, ...iPhone } = devices['iPhone 15'];
const dist = join(import.meta.dirname, '../dist');
const types = { '.html': 'text/html', '.js': 'text/javascript', '.css': 'text/css', '.json': 'application/json', '.png': 'image/png', '.svg': 'image/svg+xml' };

let server, browser, url;
const overrides = {};            // path → content, to simulate deployments

before(async () => {
  server = createServer((request, response) => {
    const path = new URL(request.url, 'http://x').pathname.replace('/darkbox/', '') || 'index.html';
    const file = join(dist, path);
    if (!(path in overrides) && !existsSync(file)) return response.writeHead(404).end();
    response.setHeader('Content-Type', types[extname(path)] || 'application/octet-stream');
    path in overrides ? response.end(overrides[path]) : createReadStream(file).pipe(response);
  });
  await new Promise(resolve => server.listen(0, resolve));
  url = `http://localhost:${server.address().port}/darkbox/`;
  browser = await chromium.launch({ args: ['--use-gl=swiftshader', '--enable-unsafe-swiftshader', '--use-fake-device-for-media-stream', '--use-fake-ui-for-media-stream'] });
});
after(async () => { await browser?.close(); server.closeAllConnections(); server.close(); });

// ── Helpers ────────────────────────────────────────────────────────────────────

async function newContext(t, options = {}) {
  const context = await browser.newContext({ ...iPhone, locale: 'zh-CN', permissions: ['camera'], reducedMotion: 'reduce', serviceWorkers: 'block', ...options });
  t.after(() => context.close());
  await context.route(/fonts\.(googleapis|gstatic)\.com/, route => route.abort());
  return context;
}

async function openApp(context) {
  const page = await context.newPage();
  page.errors = [];
  page.on('pageerror', error => page.errors.push(error.message));
  await page.addInitScript(() => {
    window.firstShown = () => __app.F[[...document.querySelectorAll('#thumbs .frame')].findIndex(frame => !frame.hidden)];
    window.openRollNamed = name => {
      document.getElementById('rollbtn').click();
      [...document.querySelectorAll('#rollmenu [role=menuitemradio]')].find(item => item.querySelector('span').textContent === name).click();
    };
  });
  await page.goto(url);
  await ready(page);
  return page;
}
const ready = page => page.waitForFunction(() => self.Darkbox?.isOpen && !['busy', 'loading'].includes(document.getElementById('status').dataset.tone));
const click = (page, selector) => page.evaluate(s => document.querySelector(s).click(), selector);

// Generated photos: 'negative' has an orange mask and a black holder around it.
const addPhotos = (page, count, { width = 2400, height = 1600, negative = false, stripes = false } = {}) =>
  page.evaluate(async ({ count, width, height, negative, stripes }) => {
    const files = [];
    for (let i = 0; i < count; i++) {
      const canvas = Object.assign(document.createElement('canvas'), { width, height }), c = canvas.getContext('2d');
      const border = negative ? width / 8 : 0, gradient = c.createLinearGradient(0, 0, width, height);
      if (negative) { gradient.addColorStop(0, 'rgb(240,170,110)'); gradient.addColorStop(1, 'rgb(150,60,20)'); }
      else { gradient.addColorStop(0, `hsl(${i * 40},70%,30%)`); gradient.addColorStop(1, `hsl(${i * 40 + 90},70%,80%)`); }
      c.fillStyle = '#000'; c.fillRect(0, 0, width, height);
      c.fillStyle = gradient; c.fillRect(border, border, width - 2 * border, height - 2 * border);
      if (stripes) { c.fillStyle = '#fff'; for (let x = 0; x < width; x += 2) c.fillRect(x, 0, 1, height); }
      files.push(new File([await new Promise(r => canvas.toBlob(r, 'image/jpeg', .9))], `photo${i}.jpg`, { type: 'image/jpeg' }));
    }
    await __app.addFiles(files, negative ? 'neg' : 'photo');
  }, { count, width, height, negative, stripes }).then(() => ready(page));

async function startRoll(page, shots) {
  await page.evaluate(() => __app.openNew('shoot'));
  await click(page, '#nrgo');
  await page.waitForFunction(() => document.body.dataset.state === 'shoot' && document.getElementById('vf').videoWidth > 0);
  for (let i = 1; i <= shots; i++) {
    await click(page, '#shut');
    await page.waitForFunction(n => __app.rolls.at(-1).shots.length === n, i);
  }
}

// Walks through the app and calls check(page, screen) on each screen. Sheets and menus are in the page all the time.
async function onEveryScreen(page, check) {
  await check(page, 'empty');
  await startRoll(page, 1);
  await check(page, 'camera');
  await page.locator('#shback').tap();
  await check(page, 'left camera');
  await addPhotos(page, 1);
  await check(page, 'photo');
  await addPhotos(page, 1, { negative: true });
  await check(page, 'negative');
  await click(page, '#rollbtn');
  await check(page, 'roll menu');
  await click(page, '#rollbtn');
  await openTable(page);
  await page.locator('#tblp').press('Enter');
  await check(page, 'viewing table');
  await page.locator('#tblp').press('Enter');      // out of the way of the taps below
  await page.locator('.tb-row').last().click();
  await page.locator('.tb-more').click();
  await check(page, 'menu of a spread roll');
  await page.locator('#tbmenu button').first().click();
  await check(page, 'words on the label');
  await page.locator('#notex').click();
  await page.locator('.tb-more').click();
  await page.locator('#tbmenu .del').click();
  await check(page, 'question before a roll is deleted');
  await page.locator('#delgo').click();
  await page.locator('.tb-line').click();
  await check(page, 'recently deleted');
  for (const text of ['已保存 3 张', '删了第 3 张', '正在冲印 1/3', '2 张没有保存成功']) {
    await page.evaluate(text => __app.toast(text, '停'), text);
    await check(page, text);
  }
  await page.evaluate(() => { __app.tableClose(); Darkbox.showNotice('3 张没有冲出来，留在待冲扫的卷里', 'reload', 'dismiss'); });
  await check(page, 'notice');
}

const removeOpenPhoto = page => click(page, '#rm');

const openTable = async page => {
  await page.locator('#tbb').tap();
  await page.waitForFunction(() => __app.tbI.every(item => item.cv));
};
const rollRow = (page, name) => page.locator(`.tb-row[aria-label^="${name}"]`);
// The pictures of the roll that is spread out, or of the circled ones
const pictures = page => page.locator('#tbw .tb-card[role=button]');
const deletedCount = page => page.evaluate(() => __app.BIN.reduce((n, entry) => n + entry.frames.length + entry.roll.shots.length, 0));
// Deletes for good what was deleted longer ago than it can be taken back
const passThirtyDays = page => page.evaluate(() => { for (const entry of __app.BIN) entry.at -= 31 * 864e5; });

// Opens the loading sheet with the box of the given film in the middle.
async function chooseFilm(page, film) {
  await page.evaluate(() => __app.openNew('shoot'));
  await page.evaluate(film => document.querySelector(`#nr .slide[data-v=${film}]`).scrollIntoView({ inline: 'center', block: 'nearest', behavior: 'instant' }), film);
  await page.waitForFunction(film => document.querySelector('#nr .slide[aria-current]')?.dataset.v === film, film);
}

// Imports film scans through the loading sheet, with the box of the given film chosen.
async function importFilm(page, film, files) {
  await chooseFilm(page, film);
  await page.locator('#nrimp').tap();
  const [chooser] = await Promise.all([page.waitForEvent('filechooser'), page.locator('#nrneg').tap()]);
  await chooser.setFiles(files);
}

// Pairs a positive, 1800 px wide so it can be told apart, with the negative on screen.
async function pairPositive(page) {
  const jpeg = await page.evaluate(async () => {
    const canvas = Object.assign(document.createElement('canvas'), { width: 1800, height: 1200 }), context = canvas.getContext('2d');
    context.fillStyle = '#48a';
    context.fillRect(0, 0, 900, 1200);
    const blob = await new Promise(resolve => canvas.toBlob(resolve, 'image/jpeg'));
    return [...new Uint8Array(await blob.arrayBuffer())];
  });
  await page.setInputFiles('#reff', { name: 'positive.jpg', mimeType: 'image/jpeg', buffer: Buffer.from(jpeg) });
  await page.waitForFunction(() => __app.F[0].ref);
  await ready(page);
}

// Deletes the given parts ('original', 'preview') of every stored photo behind the app's back.
const deleteStored = (page, ...parts) => page.evaluate(parts => new Promise(resolve => {
  indexedDB.open('darkbox').onsuccess = ({ target: { result: db } }) => {
    const transaction = db.transaction(['state', 'data'], 'readwrite');
    transaction.objectStore('state').get('library').onsuccess = ({ target }) => {
      for (const { image } of target.result.frames) for (const part of parts) transaction.objectStore('data').delete(image[part]);
    };
    transaction.oncomplete = () => { db.close(); resolve(); };
  };
}), parts);

// Makes every write of photo data fail as if storage were full, while `full` is true.
const fillStorage = page => page.evaluate(() => {
  const put = IDBObjectStore.prototype.put;
  window.full = true;
  IDBObjectStore.prototype.put = function (...args) {
    const request = put.apply(this, args);
    if (full && this.name === 'data') {
      Object.defineProperty(this.transaction, 'error', { value: new DOMException('', 'QuotaExceededError') });
      this.transaction.abort();
    }
    return request;
  };
});

const develop = page => page.evaluate(() => __app.develop()).then(() => ready(page));
const flush = page => page.evaluate(() => Darkbox.flush());
const relaunch = async page => { await flush(page); await page.reload(); await ready(page); };
const summary = page => page.evaluate(() => ({
  frames: __app.F.length,
  readable: __app.F.filter(x => x.image).length,
  shots: __app.rolls.map(r => r.shots.length),
  state: document.body.dataset.state,
  notice: document.querySelector('.dbx-notice').hidden ? '' : document.querySelector('.dbx-notice').textContent
}));
const storedCount = page => page.evaluate(() => new Promise(resolve => {
  indexedDB.open('darkbox').onsuccess = event => {
    event.target.result.transaction('data').objectStore('data').count().onsuccess = e => { event.target.result.close(); resolve(e.target.result); };
  };
}));
// Average colours on a coarse grid over the first picture of a roll.
const displayed = async (page, name) => {
  await page.evaluate(name => openRollNamed(name), name);
  await page.waitForFunction(name => document.getElementById('rolln').textContent === name && Darkbox.isReady(firstShown()), name);
  await ready(page);
  return page.evaluate(() => {
    __app.go(__app.F.indexOf(firstShown()), 1);
    const canvas = document.createElement('canvas'), context = canvas.getContext('2d'), averages = [];
    canvas.width = canvas.height = 256;
    context.drawImage(document.getElementById('cv'), 0, 0, 256, 256);
    for (let y = 0; y < 256; y += 64) for (let x = 0; x < 256; x += 64) {
      const { data } = context.getImageData(x, y, 64, 64);
      for (let channel = 0; channel < 3; channel++) {
        let sum = 0;
        for (let i = channel; i < data.length; i += 4) sum += data[i];
        averages.push(sum / 4096);
      }
    }
    return averages;
  });
};

// ── Everyday use ───────────────────────────────────────────────────────────────

test('starts empty, without sample photos', async t => {
  const page = await openApp(await newContext(t));
  assert.deepEqual(await summary(page), { frames: 0, readable: 0, shots: [], state: 'empty', notice: '' });
  assert.deepEqual(page.errors, []);
});

test('appears without waiting for the font server', async t => {
  const page = await (await newContext(t)).newPage();
  let answer;
  await page.route(/fonts\.googleapis\.com/, route => new Promise(resolve => { answer = resolve; }).then(() => route.abort()));
  await page.goto(url, { waitUntil: 'commit' });
  await page.waitForFunction(() => performance.getEntriesByName('first-contentful-paint').length && Darkbox.isOpen);
  answer();
});

test('the About sheet has the credits that the film data licence requires, and its links work', async t => {
  const page = await openApp(await newContext(t));
  await page.locator('#aboutb').tap();
  const about = page.locator('#about[open]');
  assert.match(await about.textContent(), /Andrea Volpato/);
  const ownLinks = await about.locator('a').evaluateAll(all => all.map(a => a.href).filter(href => href.startsWith(location.origin)));
  assert.equal(ownLinks.length, 5);
  for (const link of ownLinks) assert.equal((await page.request.get(link)).status(), 200, link);
});

test('a photo and its controls fit on an upright phone without scrolling the page', async t => {
  const page = await openApp(await newContext(t));
  await addPhotos(page, 1);
  for (const [width, height] of [[393, 659], [375, 553]]) {
    await page.setViewportSize({ width, height });
    const { scrolls, paneOverflow, picture, tabs } = await page.evaluate(() => {
      scrollTo(0, 100);
      const boxOf = selector => document.querySelector(selector).getBoundingClientRect();
      const pane = document.querySelector('.pane-look');
      return { scrolls: scrollY > 0, paneOverflow: pane.scrollHeight - pane.clientHeight, picture: boxOf('#cv').height, tabs: boxOf('.tabs').bottom };
    });
    assert.equal(scrolls, false);
    assert.equal(paneOverflow, 0);
    assert.equal(tabs, height);
    assert.ok(picture > 100, `the picture is ${picture}px high`);
  }
});

test('the developing line shows the stages of the photo, and touch moves through them', async t => {
  const page = await openApp(await newContext(t));
  await addPhotos(page, 1);
  await relaunch(page);
  await page.waitForFunction(() => [...document.querySelectorAll('#slot canvas')].every(canvas => canvas.width > 2));
  const colours = await page.evaluate(() => [...document.querySelectorAll('#slot canvas')].map(canvas =>
    canvas.getContext('2d').getImageData(canvas.width / 2, canvas.height / 2, 1, 1).data.join()));
  assert.equal(new Set(colours).size, 6, colours.join(' '));

  const stage = () => page.locator('#steps [aria-current]').textContent();
  const { x, y, width, height } = await page.locator('#slot').boundingBox();
  const pointAt = share => ({ x: x + width * share, y: y + height / 2 });
  await page.touchscreen.tap(pointAt(.25).x, pointAt(.25).y);
  assert.equal(await stage(), '显影');
  const lastStage = () => page.evaluate(() => [...document.querySelectorAll('#slot canvas')].at(-1).toDataURL());
  const before = await lastStage();
  await click(page, '#spaper [data-v=kodak_2383]');
  await page.waitForFunction(before => [...document.querySelectorAll('#slot canvas')].at(-1).toDataURL() !== before, before);

  const touch = await page.context().newCDPSession(page);
  const send = (type, ...touchPoints) => touch.send('Input.dispatchTouchEvent', { type, touchPoints });
  await send('touchStart', pointAt(.25));
  for (const share of [.4, .6, .8, .98]) await send('touchMove', pointAt(share));
  await send('touchEnd');
  assert.equal(await stage(), '成片');
  assert.deepEqual(page.errors, []);
});

test('a simulated photo has more grain where it is darker, and only a lamp gets a red halo', async t => {
  const page = await openApp(await newContext(t));
  const { grain, brightGrain, lamp, shirt, flower, away } = await page.evaluate(async () => {
    const scene = Object.assign(document.createElement('canvas'), { width: 1500, height: 1000 }), context = scene.getContext('2d');
    context.fillStyle = '#555';
    context.fillRect(0, 0, 1500, 1000);
    for (const [colour, x] of [['#fff', 300], ['#ebebeb', 700], ['#fa2828', 1100], ['#a5a5a5', 1300]]) {
      context.fillStyle = colour;
      context.fillRect(x, 450, 100, 100);
    }
    await __app.addFiles([new File([await new Promise(resolve => scene.toBlob(resolve))], 'lamp.png', { type: 'image/png' })], 'photo');
    // At 1:1, a patch right of each of the first three squares, one inside the grey one, and one far from them.
    __E.draw(__app.F[0], 1, 1500, 1000, false, null);
    context.drawImage(document.getElementById('cv'), 0, 0);
    const patch = x => {
      const { data } = context.getImageData(x, 480, 8, 40), sums = [0, 0, 0], reds = [];
      for (let i = 0; i < data.length; i += 4) { reds.push(data[i]); sums.forEach((_, k) => { sums[k] += data[i + k]; }); }
      return { redness: (sums[0] - sums[2]) / reds.length, spread: Math.max(...reds) - Math.min(...reds) };
    };
    return { grain: patch(100).spread, brightGrain: patch(1346).spread, lamp: patch(402).redness, shirt: patch(802).redness, flower: patch(1202).redness, away: patch(100).redness };
  });
  assert.ok(grain > 5 && grain < 80, `grain spreads over ${grain} steps`);
  assert.ok(brightGrain < grain * .65, `grain spreads over ${brightGrain} steps in a brighter area, ${grain} in a darker one`);
  const redness = `lamp ${lamp}, shirt ${shirt}, flower ${flower}, away ${away}`;
  assert.ok(lamp > away + 10, redness);
  assert.ok(Math.max(shirt, flower) < lamp / 5, redness);
});

test('photos and adjustments come back looking the same', async t => {
  const page = await openApp(await newContext(t));
  await addPhotos(page, 2);
  await page.evaluate(() => {
    const exposure = document.getElementById('sev');
    exposure.value = 1;
    exposure.dispatchEvent(new Event('input'));
    exposure.dispatchEvent(new Event('change'));
  });
  await addPhotos(page, 2, { negative: true });
  const before = [await displayed(page, 'PORTRA 400'), await displayed(page, '底片 1')].flat();
  await relaunch(page);
  assert.equal(await page.evaluate(() => document.body.dataset.kind), 'negative');
  const after = [await displayed(page, 'PORTRA 400'), await displayed(page, '底片 1')].flat();
  const difference = Math.max(...after.map((value, i) => Math.abs(value - before[i])));
  assert.ok(difference < 3, `colours moved by ${difference}`);
  assert.equal((await summary(page)).frames, 4);
  assert.ok(await page.evaluate(() => __app.F.find(x => x.sim).sim.ev) === 1);
  assert.deepEqual(page.errors, []);
});

test('an undeveloped roll survives and can be developed later', async t => {
  const page = await openApp(await newContext(t));
  await startRoll(page, 3);
  await relaunch(page);
  assert.deepEqual(await summary(page), { frames: 0, readable: 0, shots: [3], state: 'shoot', notice: '' });
  await develop(page);
  await relaunch(page);
  assert.deepEqual(await summary(page), { frames: 3, readable: 3, shots: [0], state: 'work', notice: '' });
  assert.deepEqual(page.errors, []);
});

test('the viewing table has one row per roll, and a tap spreads a roll', async t => {
  const page = await openApp(await newContext(t));
  await addPhotos(page, 8, { width: 600, height: 400 });
  await startRoll(page, 1);
  await openTable(page);
  assert.equal(await page.locator('.tb-row').count(), 1);       // a roll that is not full stays out of sight
  await page.locator('#tbx').tap();
  await page.evaluate(() => { __app.rolls.at(-1).cap = 2; });   // the next shot fills the roll
  await click(page, '#shut');
  await page.waitForFunction(() => __app.rolls.at(-1).shots.length === 2);

  await openTable(page);
  const [negatives, photos] = [page.locator('.tb-row').first(), page.locator('.tb-row').last()];
  assert.match(await negatives.getAttribute('aria-label'), /2 张，待冲扫$/);
  await negatives.tap();
  assert.equal(await pictures(page).count(), 2);
  await pictures(page).first().tap();
  await page.waitForFunction(() => document.getElementById('tbbigc').width > 500);   // the sharp one
  await page.locator('#tbbig').tap();
  assert.equal(await page.locator('#tbbig').isVisible(), false);

  await photos.tap();                                           // only one roll is spread at a time
  assert.equal(await pictures(page).count(), 8);
  const tops = await pictures(page).evaluateAll(cards => cards.map(card => Math.round(card.getBoundingClientRect().y)));
  assert.deepEqual([new Set(tops).size, new Set(tops.slice(0, 4)).size], [2, 1]);      // strips of four, as the roll is short
  await pictures(page).nth(2).tap();
  await page.waitForFunction(() => document.getElementById('bigi').naturalWidth > 0);
  await page.locator('#bigend').tap();
  await page.waitForFunction(() => !document.getElementById('big').open);
  assert.equal(await page.evaluate(() => document.getElementById('tb').open), true);
  await photos.tap();
  assert.equal(await pictures(page).count(), 0);
  await page.locator('#tbx').tap();
  await page.waitForFunction(() => document.body.dataset.state === 'shoot');

  await develop(page);
  await openTable(page);
  assert.equal(await pictures(page).count(), 2, 'the roll just developed is spread');
  assert.deepEqual(page.errors, []);
});

test('circled pictures are collected, can be laid elsewhere, and come back after a relaunch', async t => {
  const page = await openApp(await newContext(t));
  await addPhotos(page, 6);
  await openTable(page);
  await page.locator('.tb-row').tap();
  await pictures(page).nth(1).tap();
  await page.locator('#bigpk').tap();
  assert.equal(await page.locator('#bigpk').getAttribute('aria-pressed'), 'true');
  await page.evaluate(() => __app.bigGo(1));
  await page.waitForFunction(() => document.getElementById('bigpk').getAttribute('aria-pressed') === 'false');
  await page.locator('#bigpk').tap();
  await page.locator('#bigend').tap();
  assert.match(await page.locator('.tb-row').getAttribute('aria-label'), /圈了 2 张$/);

  await page.locator('#tbpk').tap();
  await page.waitForFunction(() => __app.tbI.length === 2 && __app.tbI.every(item => item.cv));
  const middle = async () => { const { x, y, width, height } = await pictures(page).first().boundingBox(); return { x: x + width / 2, y: y + height / 2 }; };
  const { x, y } = await middle(), target = { x: x + 40, y: y + 190 };
  await page.mouse.move(x, y);
  await page.mouse.down();
  await page.waitForFunction(() => __app.tbI[0].el.classList.contains('up'));
  await page.mouse.move(target.x, target.y);
  await page.mouse.up();
  const isAtTarget = async () => { const at = await middle(); assert.ok(Math.hypot(at.x - target.x, at.y - target.y) < 3, JSON.stringify([at, target])); };
  await isAtTarget();
  await relaunch(page);
  await openTable(page);
  await page.locator('#tbpk').tap();
  await isAtTarget();
  assert.equal(await pictures(page).count(), 2);
  assert.deepEqual(page.errors, []);
});

test('the keys of the large view act only on the picture that is on the screen', async t => {
  const page = await openApp(await newContext(t));
  await addPhotos(page, 6);
  await page.evaluate(() => { for (const n of [1, 3, 5]) __app.F[n].pick = true; });
  const left = () => page.evaluate(() => __app.F.map(__app.noOf));
  await openTable(page);
  await page.locator('#tbpk').tap();
  await pictures(page).first().tap();
  await page.locator('#bigdel').tap();
  await click(page, '#bigdel');                                 // at once again, before the next one shows
  assert.deepEqual(await left(), [1, 3, 4, 5, 6]);
  await page.locator('#bigdel').tap();
  assert.deepEqual(await left(), [1, 3, 5, 6]);
  await page.locator('#bigdel').tap();                          // the last circled one
  assert.deepEqual(await left(), [1, 3, 5]);
  assert.equal(await page.evaluate(() => document.getElementById('big').open), false);
  assert.deepEqual(page.errors, []);
});

test('a deleted roll comes back as it was, together with pictures deleted from it earlier', async t => {
  const page = await openApp(await newContext(t));
  await addPhotos(page, 3);
  await removeOpenPhoto(page);
  await relaunch(page);
  await page.evaluate(() => { __app.rolls.at(-1).note = 'later'; __app.delRoll(__app.rolls.at(-1)); });
  await page.locator('#toastk').tap();
  assert.equal(await page.evaluate(() => __app.F.length), 2);
  await page.evaluate(() => __app.delRoll(__app.rolls.at(-1)));
  await openTable(page);
  await page.getByRole('button', { name: /^最近删除/ }).tap();
  await page.locator('.tb-row').tap();
  await page.getByRole('menuitem', { name: '放回去' }).tap();
  assert.deepEqual(await page.evaluate(() => [__app.F.map(__app.noOf), __app.rolls.at(-1).note, __app.BIN.length]), [[1, 2, 3], 'later', 0]);
  assert.deepEqual(page.errors, []);
});

test('a spread roll fits the width of the table, whatever is in it', async t => {
  const page = await openApp(await newContext(t));
  await addPhotos(page, 40, { width: 200, height: 300 });
  await page.evaluate(() => __app.tableOpen());
  await page.locator('.tb-row').tap();
  const edges = await pictures(page).evaluateAll(cards => cards.map(card => card.getBoundingClientRect().right));
  assert.equal(edges.length, 40);
  assert.ok(Math.max(...edges) <= page.viewportSize().width, String(Math.max(...edges)));
});

test('the viewing table can be used with the keyboard', async t => {
  const page = await openApp(await newContext(t));
  await addPhotos(page, 3);
  await openTable(page);
  const focused = () => page.evaluate(() => document.activeElement.getAttribute('aria-label'));
  await page.locator('.tb-row').focus();
  await page.keyboard.press('Enter');
  const row = await focused();
  assert.match(row, /3 张$/);
  await page.keyboard.press('Tab');
  assert.match(await focused(), /更多$/);
  await page.keyboard.press('Tab');
  const first = await focused();
  await page.keyboard.press('Enter');
  await page.waitForFunction(() => document.getElementById('bigi').naturalWidth > 0);
  await page.keyboard.press('Escape');
  assert.equal(await focused(), first);

  await page.keyboard.press('Shift+Tab');
  await page.keyboard.press('Enter');
  await page.getByRole('menuitem', { name: '选几张' }).press('Enter');
  assert.match(await focused(), /更多$/);
});

test('a picture on the viewing table that cannot be read says so, and no other opens instead', async t => {
  const page = await openApp(await newContext(t));
  await addPhotos(page, 2);
  await page.evaluate(() => { __app.F[1].pick = true; });
  await flush(page);
  await deleteStored(page, 'original', 'preview');
  await relaunch(page);
  await page.locator('#tbb').tap();
  await page.locator('#tbpk').tap();
  await pictures(page).first().tap();
  await page.waitForFunction(() => document.getElementById('toastt').textContent === '这张读不出来');
  assert.equal(await page.evaluate(() => document.getElementById('big').open), false);
});

test('several pictures can be chosen, deleted at once, and taken back', async t => {
  const page = await openApp(await newContext(t));
  await addPhotos(page, 6);
  await openTable(page);
  await page.locator('.tb-row').tap();
  await page.locator('.tb-more').tap();
  await page.getByRole('menuitem', { name: '选几张' }).tap();
  for (const n of [0, 2, 5, 2]) await pictures(page).nth(n).tap();   // the third is chosen and left again
  assert.equal(await page.locator('#tbseln').textContent(), '选了 2 张');
  await page.locator('#tbsdel').tap();
  assert.deepEqual(await page.evaluate(() => __app.F.map(__app.noOf)), [2, 3, 4, 5]);
  await page.locator('#toastk').tap();
  assert.deepEqual(await page.evaluate(() => __app.F.map(__app.noOf)), [1, 2, 3, 4, 5, 6]);
  assert.deepEqual(page.errors, []);
});

test('words written on a label stay as written, in any language', async t => {
  const page = await openApp(await newContext(t, { locale: 'en-US' }));
  await addPhotos(page, 1);
  await openTable(page);
  await page.locator('.tb-row').tap();
  await page.locator('.tb-more').tap();
  await page.locator('#tbmenu button').first().tap();
  await page.locator('#notei').fill('保存');                  // also a text of the app, which has an English form
  await page.locator('#noteq .btn').tap();
  await relaunch(page);
  await openTable(page);
  assert.match(await page.locator('.tb-day').textContent(), /保存/);
});

test('a roll is saved picture by picture, or as one contact sheet', async t => {
  const page = await openApp(await newContext(t)), files = [];
  page.on('download', download => files.push(download));
  await addPhotos(page, 8, { width: 600, height: 400 });
  await openTable(page);
  await page.locator('.tb-row').tap();
  const choose = async (name, message) => {
    await page.locator('.tb-more').tap();
    await page.getByRole('menuitem', { name }).tap();
    await page.waitForFunction(message => document.getElementById('toastt').textContent === message, message);
  };
  await choose('保存整卷', '已保存 8 张');
  await choose('印样存成一张图', '印样已保存');
  while (files.length < 9) await page.waitForEvent('download');
  assert.equal(new Set(files.map(file => file.suggestedFilename())).size, 9);
  const sheet = readFileSync(await files.at(-1).path(), 'base64');
  const [width, height] = await page.evaluate(async sheet => {
    const picture = await createImageBitmap(await (await fetch(`data:image/jpeg;base64,${sheet}`)).blob());
    return [picture.width, picture.height];
  }, sheet);
  assert.ok(width === 2400 && height < width, `${width} x ${height}`);
  assert.deepEqual(page.errors, []);
});

test('a picture takes the same room on a strip as the picture that is drawn into it', async t => {
  const page = await openApp(await newContext(t));
  await addPhotos(page, 1);
  await addPhotos(page, 1, { width: 400, height: 600 });
  const shapes = await page.evaluate(async () => {
    const shapes = [];
    for (const x of __app.F) {
      const { width, height } = await createImageBitmap(await __app.jpg(x)), size = __app.filmSize({ x });
      shapes.push([width / height, size[0] / size[1]]);
    }
    return shapes;
  });
  for (const [drawn, planned] of shapes) assert.ok(Math.abs(drawn - planned) < .01, JSON.stringify(shapes));
});

for (const reducedMotion of ['no-preference', 'reduce']) test(`a tapped film box comes to rest in the middle, larger than the others (reduced motion: ${reducedMotion})`, async t => {
  const page = await openApp(await newContext(t, { reducedMotion }));
  await page.evaluate(async () => { __app.openNew('shoot'); await Promise.all(document.getElementById('nr').getAnimations().map(animation => animation.finished)); });
  const chosen = () => page.evaluate(() => document.querySelector('#nr .slide[aria-current]').dataset.v);
  for (let n = 0; n < 3; n++) {
    const before = await chosen();
    const edge = await page.locator('#nrc').boundingBox();
    await page.touchscreen.tap(edge.x + edge.width - 12, edge.y + edge.height * .7);
    await page.waitForFunction(before => document.querySelector('#nr .slide[aria-current]').dataset.v !== before, before);
    await page.waitForFunction(() => {
      const middle = element => { const { left, width } = element.getBoundingClientRect(); return left + width / 2; };
      const slide = document.querySelector('#nr .slide[aria-current]'), [box, other] = [slide, slide.previousElementSibling].map(slide => slide.querySelector('.ctn'));
      return Math.abs(middle(box) - middle(document.getElementById('nrc'))) < 2 && box.getBoundingClientRect().width > 1.5 * other.getBoundingClientRect().width;
    });
  }
});

test('the loupe comes out by a tap, moves by its glass, turns by its ring, and goes back at the edge', async t => {
  const page = await openApp(await newContext(t));
  await addPhotos(page, 2);
  await page.locator('#tbb').tap();
  await page.locator('#tblp').focus();   // must not scroll the table, or the touches below miss
  const touch = await page.context().newCDPSession(page);
  const loupe = () => page.evaluate(() => {
    const { x, y, width } = document.getElementById('tblp').getBoundingClientRect();
    return { x: x + width / 2, y: y + width / 2, isOut: document.getElementById('tblp').getAttribute('aria-expanded') === 'true' };
  });
  const dragTo = async (x, y, from) => {
    from ??= await loupe();
    await touch.send('Input.dispatchTouchEvent', { type: 'touchStart', touchPoints: [from] });
    for (const step of [.5, 1]) await touch.send('Input.dispatchTouchEvent', { type: 'touchMove', touchPoints: [{ x: from.x + (x - from.x) * step, y: from.y + (y - from.y) * step }] });
    await touch.send('Input.dispatchTouchEvent', { type: 'touchEnd', touchPoints: [] });
  };
  const { width } = page.viewportSize(), rest = await loupe();
  await page.touchscreen.tap(width - 20, rest.y);
  assert.equal((await loupe()).isOut, true);
  await dragTo(150, 200);
  const { x, y, isOut } = await loupe();
  assert.deepEqual([Math.round(x), Math.round(y), isOut], [150, 200, true]);
  const strength = () => page.locator('#tblp').getAttribute('aria-description');
  const before = await strength();
  const ring = await page.evaluate(() => document.getElementById('tblp').offsetWidth * .457);
  await dragTo(x, y + ring, { x: x + ring, y });   // from the right of the ring to its bottom
  assert.notEqual(await strength(), before);
  assert.deepEqual(await loupe(), { x, y, isOut });
  await dragTo(width - 5, 200);
  assert.deepEqual(await loupe(), rest);

  await page.touchscreen.tap(width - 20, rest.y);
  await dragTo(150, 450);
  await page.setViewportSize({ width: 740, height: 343 });
  await page.waitForFunction(() => document.getElementById('tblp').getAttribute('aria-expanded') === 'false');
  assert.deepEqual(page.errors, []);
});

test('a touch that stops the gliding viewing table opens nothing', async t => {
  const page = await openApp(await newContext(t));
  await addPhotos(page, 10, { width: 600, height: 400 });
  await page.evaluate(() => { for (const x of __app.F) x.pick = true; });   // two columns, more than a screen
  await openTable(page);
  await page.locator('#tbpk').tap();
  await page.waitForFunction(() => __app.tbI.length === 10 && __app.tbI.every(item => item.cv));
  const touch = await page.context().newCDPSession(page);
  let timestamp = Date.now() / 1000;            // a swift swipe, however slowly it gets to the page
  const send = (type, ...touchPoints) => touch.send('Input.dispatchTouchEvent', { type, touchPoints, timestamp: timestamp += .016 });
  const position = () => page.evaluate(() => document.getElementById('tbw').style.transform);

  await send('touchStart', { x: 100, y: 500 });
  for (let y = 480; y >= 380; y -= 20) await send('touchMove', { x: 100, y });
  const released = await position();
  await send('touchEnd');
  await page.waitForFunction(released => document.getElementById('tbw').style.transform !== released, released);
  await page.touchscreen.tap(100, 300);
  const stopped = await position();
  await page.waitForTimeout(300);
  assert.equal(await position(), stopped);
  assert.equal(await page.evaluate(() => document.getElementById('big').open), false);

  await page.touchscreen.tap(100, 300);
  await page.waitForFunction(() => document.getElementById('big').open);
});

test('closing the viewing table while it paints leaves the open photo on screen', async t => {
  const page = await openApp(await newContext(t));
  await addPhotos(page, 6, { negative: true });
  await addPhotos(page, 1);
  await relaunch(page);                           // the negatives are not loaded now
  const shown = () => page.evaluate(() => document.getElementById('cv').toDataURL());
  const before = await shown();
  for (const delay of [0, 50, 100, 200]) {
    await page.evaluate(async delay => {
      __app.tableOpen();
      await new Promise(resolve => setTimeout(resolve, delay));
      __app.tableClose();
      await new Promise(resolve => setTimeout(resolve, 600));
    }, delay);
    assert.ok(await shown() === before, `closed after ${delay} ms`);
  }
});

// Replaces the camera with a still picture: red grows from left to right, green downwards.
const useGradientCamera = (page, width, height) => page.evaluate(([width, height]) => {
  const canvas = Object.assign(document.createElement('canvas'), { width, height }), context = canvas.getContext('2d');
  window.cameraCanvas = canvas;
  const pixels = context.createImageData(width, height);
  for (let i = 0; i < width * height; i++) pixels.data.set([i % width / width * 255, Math.floor(i / width) / height * 255, 0, 255], i * 4);
  setInterval(() => context.putImageData(pixels, 0, 0), 100);
  navigator.mediaDevices.getUserMedia = async () => canvas.captureStream(10);
}, [width, height]);

for (const { name, camera, format, ratio, lens = 50 } of [
  { name: 'upright 135', camera: [900, 1600], format: '135', ratio: 2 / 3 },
  { name: 'upright 135 with a wider lens', camera: [900, 1600], format: '135', ratio: 2 / 3, lens: 35 },
  { name: 'sideways 135', camera: [1600, 900], format: '135', ratio: 3 / 2 },
  { name: 'upright 120', camera: [900, 1600], format: '120', ratio: 1 }
]) test(`a shot is what the finder shows: ${name}`, async t => {
  const page = await openApp(await newContext(t));
  await useGradientCamera(page, ...camera);
  await startRoll(page, 0);
  await page.evaluate(format => { __app.rolls[0].fmt = format; }, format);
  do await click(page, '#fl');                    // also redraws the finder
  while (await page.textContent('#fl') !== `${lens}mm`);
  assert.ok(await page.evaluate(() => document.getElementById('shut').getBoundingClientRect().bottom <= innerHeight), 'the shutter is on screen');
  await click(page, '#shut');
  await page.waitForFunction(() => __app.rolls[0].shots.length === 1);
  // The gradient tells which part of the camera picture each corner shows.
  const [shown, shot] = await page.evaluate(async () => {
    for (let i = 0; i < 2; i++) await new Promise(requestAnimationFrame);   // the finder follows the lens within a frame
    const corners = (source, width, height) => {
      const context = Object.assign(document.createElement('canvas'), { width, height }).getContext('2d');
      context.drawImage(source, 0, 0);
      return [[1, 1], [width - 2, height - 2]].flatMap(([x, y]) => [...context.getImageData(x, y, 1, 1).data].slice(0, 2).map(value => value / 255));
    };
    const finder = document.getElementById('dbx-finder'), picture = await createImageBitmap(__app.rolls[0].shots[0]);
    return [corners(finder, finder.width, finder.height), corners(picture, picture.width, picture.height)];
  });
  shown.forEach((edge, i) => assert.ok(Math.abs(edge - shot[i]) < .025, `edge ${i}: finder ${edge}, shot ${shot[i]}`));
  const width = (shot[2] - shot[0]) * camera[0], height = (shot[3] - shot[1]) * camera[1];
  assert.ok(Math.abs(width / height - ratio) < .04, `ratio ${width / height}`);
  // 26 mm covers the camera's long side, so a lens has a diagonal of 26/lens of a full 3:2 frame.
  const diagonal = 26 / lens * 1600 * Math.hypot(1, 2 / 3);
  assert.ok(Math.abs(Math.hypot(width, height) / diagonal - 1) < .03, `diagonal ${Math.hypot(width, height)}`);
  await relaunch(page);
  assert.equal(await page.textContent('#fl'), `${lens}mm`);
});

test('the finder follows a phone turned sideways', async t => {
  const page = await openApp(await newContext(t));
  await useGradientCamera(page, 900, 1600);
  await startRoll(page, 0);
  const finderIs = (minWidth, ratio) => page.waitForFunction(([minWidth, ratio]) => {
    const { width, height } = document.getElementById('finder').getBoundingClientRect();
    return width > minWidth && height <= innerHeight && Math.abs(width / height - ratio) < .05;
  }, [minWidth, ratio], { timeout: 5000 });
  await finderIs(200, 2 / 3);
  await page.setViewportSize({ width: 734, height: 343 });
  await finderIs(150, 2 / 3);                     // the camera picture has not turned yet
  await page.evaluate(() => { cameraCanvas.width = 1600; cameraCanvas.height = 900; });
  await finderIs(300, 3 / 2);
});

test('the finder keeps its shape and the shutter stays on small screens', async t => {
  const page = await openApp(await newContext(t));
  await startRoll(page, 0);
  for (const [cameraWidth, cameraHeight, screens] of [
    [900, 1600, [[320, 454], [320, 568], [375, 553], [393, 852]]],
    [1600, 900, [[568, 320], [667, 375], [844, 390], [320, 454], [1280, 720]]]
  ]) {
    await useGradientCamera(page, cameraWidth, cameraHeight);
    await page.evaluate(async () => { document.getElementById('vf').srcObject = await navigator.mediaDevices.getUserMedia(); });
    await page.waitForFunction(width => document.getElementById('vf').videoWidth === width, cameraWidth);
    for (const [width, height] of screens) for (const format of ['135', '120']) {
      await page.setViewportSize({ width, height });
      await page.evaluate(format => { document.body.dataset.fmt = __app.rolls[0].fmt = format; dispatchEvent(new Event('resize')); }, format);
      const { ratio, bottom } = await page.evaluate(() => {
        const finder = document.getElementById('finder').getBoundingClientRect();
        return { ratio: finder.width / finder.height, bottom: document.getElementById('shut').getBoundingClientRect().bottom };
      });
      const expected = format === '120' ? 1 : cameraWidth < cameraHeight ? 2 / 3 : 3 / 2;
      assert.ok(Math.abs(ratio - expected) < .02 && bottom <= height, `${width}×${height}, ${format}: ratio ${ratio}, shutter ends at ${bottom}`);
    }
  }
});

test('the camera cannot be dragged up and down, and what scrolls still does', async t => {
  const page = await openApp(await newContext(t));
  const touch = await page.context().newCDPSession(page);
  await page.evaluate(() => { window.pans = 0; addEventListener('pointercancel', () => pans++, true); });
  // The browser cancels the pointer when it takes a touch over to scroll, even on a page that fits.
  const pansAfter = async (selector, x, y) => {
    const box = await page.locator(selector).boundingBox(), from = { x: box.x + box.width / 2, y: box.y + box.height / 2 };
    const send = (type, ...touchPoints) => touch.send('Input.dispatchTouchEvent', { type, touchPoints });
    await page.evaluate(() => { pans = 0; });
    await send('touchStart', from);
    for (let i = 1; i <= 5; i++) await send('touchMove', { x: from.x + x * i / 5, y: from.y + y * i / 5 });
    await send('touchEnd');
    return page.evaluate(() => pans);
  };
  await page.evaluate(() => __app.openNew('shoot'));
  assert.equal(await pansAfter('#nr .car', 0, 100), 0, 'cartons, up and down');
  assert.equal(await pansAfter('#nr .car', -100, 0), 1, 'cartons, sideways');
  await page.keyboard.press('Escape');
  await startRoll(page, 0);
  for (const selector of ['.band', '#finder', '.cam-bot']) assert.equal(await pansAfter(selector, 0, 100), 0, selector);
  await page.setViewportSize({ width: 740, height: 343 });
  assert.equal(await pansAfter('#finder', 0, 100), 0, 'finder, sideways phone');
});

test('an update does not take the library away from another window', async t => {
  const context = await newContext(t), first = await openApp(context);
  assert.equal(await first.evaluate(() => Darkbox.ownsLibrary()), true);
  const second = await openApp(context);
  assert.deepEqual([await first.evaluate(() => Darkbox.ownsLibrary()), await second.evaluate(() => Darkbox.ownsLibrary())], [false, true]);
});

test('the focal length can be changed by touch, also after a shot', async t => {
  const page = await openApp(await newContext(t));
  await startRoll(page, 1);
  await page.locator('#fl').tap();
  assert.equal(await page.textContent('#fl'), '50mm');
  await page.locator('#fl').tap();
  assert.equal(await page.textContent('#fl'), '28mm');
});

test('the roll menu opens from the camera while the film strip is away', async t => {
  const page = await openApp(await newContext(t));
  await addPhotos(page, 1);
  await startRoll(page, 1);
  await page.locator('#shmemo').tap();
  await page.locator('#rollmenu [role=menuitemradio]').first().tap();
  assert.equal((await summary(page)).state, 'work');
  await page.locator('#rollbtn').tap();
  await page.locator('#rollmenu .live').tap();
  await page.setViewportSize({ width: 844, height: 390 });
  await page.locator('#shmemo').tap();
  await page.locator('#rollmenu [role=menuitemradio]').first().tap({ timeout: 5000 });
  assert.equal((await summary(page)).state, 'work');
});

test('imported photos share the film of their roll, which cannot be changed', async t => {
  const page = await openApp(await newContext(t));
  const rolls = () => page.evaluate(() => __app.rolls.map(roll => [roll.film, __app.F.filter(frame => frame.roll === roll.id && frame.sim.film === roll.film).length]));
  const importPhotos = async (film, buffer = photo) => {
    await chooseFilm(page, film);
    await page.locator('#nrimp').tap();
    const [chooser] = await Promise.all([page.waitForEvent('filechooser'), page.locator('#nrph').tap()]);
    await chooser.setFiles({ name: 'photo.jpg', mimeType: 'image/jpeg', buffer });
  };
  const isShown = film => page.waitForFunction(film => __app.F.at(-1)?.sim.film === film && Darkbox.isReady(__app.F.at(-1)), film);
  const photo = Buffer.from(await page.evaluate(async () => {
    const canvas = Object.assign(document.createElement('canvas'), { width: 600, height: 400 });
    canvas.getContext('2d').fillRect(0, 0, 300, 400);
    return [...new Uint8Array(await (await new Promise(done => canvas.toBlob(done, 'image/jpeg'))).arrayBuffer())];
  }));
  await importPhotos('kodak_gold_200');
  await isShown('kodak_gold_200');
  await importPhotos('kodak_ektar_100');
  await isShown('kodak_ektar_100');
  await relaunch(page);
  await addPhotos(page, 1);                       // joins the open roll
  assert.deepEqual(await rolls(), [['kodak_gold_200', 1], ['kodak_ektar_100', 2]]);
  assert.deepEqual(await page.evaluate(() => ['lockbox', 'films'].map(id => document.getElementById(id).offsetHeight > 0)), [true, false]);

  await startRoll(page, 1);
  await importPhotos('kodak_gold_200', Buffer.from('not a picture'));
  await page.waitForFunction(() => document.getElementById('msg').textContent.startsWith('打不开'));
  await page.waitForFunction(() => __app.rolls.length === 3);
  assert.equal(await page.evaluate(() => document.body.dataset.state), 'shoot');   // back on the roll in the camera
  assert.deepEqual(await page.evaluate(() => __app.rolls.map(roll => roll.shots.length)), [0, 0, 1]);
  assert.deepEqual(page.errors, []);
});

test('everything imported as a negative stays one', async t => {
  const page = await openApp(await newContext(t));
  // One with an orange mask, and three pictures without any that show something else.
  const files = await page.evaluate(async () => {
    const pictures = [];
    for (let i = 0; i < 4; i++) {
      const canvas = Object.assign(document.createElement('canvas'), { width: 1500, height: 1000 }), context = canvas.getContext('2d');
      context.fillStyle = i ? '#999' : 'rgb(220,140,80)';
      context.fillRect(0, 0, 1500, 1000);
      context.fillStyle = i ? '#444' : 'rgb(150,60,20)';
      for (let k = 0; k < 9; k++) context.fillRect((i * 337 + k * 211) % 1300, (i * 173 + k * k * 97) % 800, 160 + 40 * i, 120);
      const blob = await new Promise(resolve => canvas.toBlob(resolve, 'image/jpeg'));
      pictures.push([...new Uint8Array(await blob.arrayBuffer())]);
    }
    return pictures;
  }).then(all => all.map((bytes, i) => ({ name: `n${i}.jpg`, mimeType: 'image/jpeg', buffer: Buffer.from(bytes) })));
  const sides = () => page.evaluate(() => __app.F.map(frame => frame.sim ? 'digital' : 'negative'));
  await importFilm(page, 'kodak_portra_400', files.slice(1));
  await page.waitForFunction(() => __app.F.length === 3); await ready(page);
  await page.setInputFiles('#file', files);
  await page.waitForFunction(() => __app.F.length === 7); await ready(page);
  await page.setInputFiles('#file', files.slice(1, 2));
  await page.waitForFunction(() => __app.F.length === 8); await ready(page);
  assert.deepEqual(await sides(), Array(8).fill('negative'));
  assert.equal(await page.evaluate(() => document.body.dataset.kind), 'negative');
  assert.deepEqual(page.errors, []);
});

test('scanned slides keep their own colours, also after a relaunch', async t => {
  const page = await openApp(await newContext(t));
  const jpeg = await page.evaluate(async () => {
    const canvas = Object.assign(document.createElement('canvas'), { width: 1500, height: 1000 }), context = canvas.getContext('2d');
    context.fillStyle = 'rgb(192,57,43)';
    context.fillRect(0, 0, 1500, 1000);
    return [...new Uint8Array(await (await new Promise(resolve => canvas.toBlob(resolve, 'image/jpeg', 1))).arrayBuffer())];
  });
  await importFilm(page, 'fujifilm_provia_100f', { name: 'slide.jpg', mimeType: 'image/jpeg', buffer: Buffer.from(jpeg) });
  await page.waitForFunction(() => __app.F.length === 1); await ready(page);
  const colour = () => page.evaluate(() => {
    const context = Object.assign(document.createElement('canvas'), { width: 1, height: 1 }).getContext('2d');
    __E.draw(__app.F[0], 1, 600, 400, false, null);
    context.drawImage(document.getElementById('cv'), 300, 200, 1, 1, 0, 0, 1, 1);
    return [...context.getImageData(0, 0, 1, 1).data.slice(0, 3)];
  });
  const isOriginal = shown => shown.every((value, i) => Math.abs(value - [192, 57, 43][i]) <= 4);
  assert.ok(isOriginal(await colour()), `${await colour()}`);
  await relaunch(page);
  await page.waitForFunction(() => Darkbox.isReady(__app.F[0]));
  assert.ok(isOriginal(await colour()), `${await colour()}`);
  await page.evaluate(bytes => __app.addFiles([new File([new Uint8Array(bytes)], 'second.jpg', { type: 'image/jpeg' })]), jpeg);
  await page.waitForFunction(() => __app.F.length === 2 && Darkbox.isReady(__app.F[1]));
  assert.deepEqual(await page.evaluate(() => __app.rolls.map(roll => [roll.film, __app.F.filter(frame => frame.roll === roll.id).length])), [['fujifilm_provia_100f', 2]]);
  assert.deepEqual(page.errors, []);
});

test('the page and the manifest name icons that exist, in the stated size', async t => {
  const page = await openApp(await newContext(t));
  const wrong = await page.evaluate(async () => {
    const { icons } = await (await fetch(document.querySelector('link[rel=manifest]').href)).json();
    const links = [...document.querySelectorAll('link[rel=icon], link[rel=apple-touch-icon]')].map(link => ({ src: link.href }));
    const sizeOf = async src => { const { width, height } = await createImageBitmap(await (await fetch(src)).blob()); return `${width}x${height}`; };
    const found = await Promise.all([...icons, ...links].map(async ({ src, sizes }) => ({ src, sizes, size: await sizeOf(src).catch(() => 'missing') })));
    return found.filter(({ sizes, size }) => size === 'missing' || (sizes && sizes !== size));
  });
  assert.deepEqual(wrong, []);
});

test('only input fields can be selected, on every screen', async t => {
  await onEveryScreen(await openApp(await newContext(t)), async (page, screen) => assert.deepEqual(await page.evaluate(() =>
    [...document.body.querySelectorAll('*')].filter(element => !element.matches('input, textarea') && getComputedStyle(element).userSelect !== 'none').map(element => element.outerHTML.slice(0, 80))), [], screen));
});

test('every setting shows what was chosen, and keeps it', async t => {
  const page = await openApp(await newContext(t, { reducedMotion: 'no-preference' }));
  const choices = { setlang: 'en', setth: 'dark', setfl: 'on' };
  const chosen = () => page.evaluate(ids => ids.map(id => document.querySelector(`#${id} [aria-checked=true]`).dataset.v), Object.keys(choices));
  await page.locator('#aboutb').tap();
  for (const [id, value] of Object.entries(choices)) await page.locator(`#${id} [data-v=${value}]`).tap();
  assert.deepEqual(await chosen(), Object.values(choices));
  await relaunch(page);
  assert.deepEqual(await chosen(), Object.values(choices));
  await page.emulateMedia({ reducedMotion: 'reduce' });   // no flicker then, and the setting says why
  await page.locator('#aboutb').tap();
  assert.ok(await page.locator('#setflw').isVisible());
  assert.ok(await page.locator('#setfl [data-v=on]').isDisabled());
});

// Runs in the page: how well one-pixel stripes survived.
function measureStripes(picture) {
  const canvas = document.createElement('canvas'), context = canvas.getContext('2d');
  canvas.width = canvas.height = 100;
  context.drawImage(picture, -1000, -1000);
  const { data } = context.getImageData(0, 50, 100, 1);
  let sum = 0;
  for (let i = 4; i < data.length; i += 4) sum += Math.abs(data[i] - data[i - 4]);
  return { width: picture.width, contrast: sum / 99 };
}

test('the open frame is never hidden under the roll key', async t => {
  const page = await openApp(await newContext(t));
  await addPhotos(page, 9, { width: 600, height: 400 });
  for (const [width, height, side] of [[393, 700, 'x'], [1280, 620, 'y']]) {
    await page.setViewportSize({ width, height });
    await page.evaluate(() => { __app.go(8, 1); document.querySelector('#thumbs [aria-current]').scrollIntoView(); });
    await page.locator('#cv').tap();
    await page.waitForFunction(() => document.getElementById('bigi').naturalWidth > 0);
    for (let n = 0; n < 8; n++) {
      await page.evaluate(() => __app.bigGo(-1));
      const overlap = await page.evaluate(side => {
        const [key, frame] = ['rollbtn', 'thumbs'].map(id => document.getElementById(id)).map((element, i) => (i ? element.querySelector('[aria-current]') : element).getBoundingClientRect());
        return side === 'x' ? key.right - frame.left : key.bottom - frame.top;
      }, side);
      assert.ok(overlap <= 0, `${width}×${height}, ${n + 1} back: ${overlap}px under the key`);
    }
    await page.evaluate(() => __app.bigClose());
  }
});

test('the large view shows full detail, and follows a swipe to a photo that is not loaded yet', async t => {
  const page = await openApp(await newContext(t));
  await addPhotos(page, 1, { width: 2400, height: 1600, stripes: true });
  await addPhotos(page, 1, { width: 1500, height: 1000 });
  await page.evaluate(() => { __app.B.on = 'none'; __app.go(0, 1); });
  await flush(page);
  await relaunch(page);
  await page.locator('#cv').tap();
  const shows = width => page.waitForFunction(width => document.getElementById('bigi').naturalWidth === width, width, { timeout: 10000 });
  const [first, second] = await page.evaluate(() => __app.F.map(frame => frame.image.width));
  await page.waitForFunction(() => document.getElementById('bigi').naturalWidth > 0);
  await page.evaluate(() => __app.bigGo(-1));
  await shows(first);
  await page.waitForFunction(measure => eval(measure)(document.getElementById('bigi')).contrast > 40, `(${measureStripes})`, { timeout: 10000 });
  await page.evaluate(() => __app.bigGo(1));
  await shows(second);
  await page.locator('#bigx').tap();
  assert.equal(await page.evaluate(() => document.getElementById('big').open), false);
  assert.deepEqual(page.errors, []);
});

test('in the large view a long press plays the developing, and a tap zooms', async t => {
  const page = await openApp(await newContext(t));
  await addPhotos(page, 1);
  await page.locator('#cv').tap();
  await page.waitForFunction(() => document.getElementById('bigi').naturalWidth);
  const touch = await page.context().newCDPSession(page);
  const send = (type, ...touchPoints) => touch.send('Input.dispatchTouchEvent', { type, touchPoints });
  const isPlaying = expected => page.waitForFunction(expected => ('play' in document.getElementById('big').dataset) === expected, expected, { timeout: 5000 });
  await send('touchStart', { x: 200, y: 330 });
  await isPlaying(true);
  await send('touchEnd');
  await isPlaying(false);
  const zoom = () => page.evaluate(() => new DOMMatrix(document.getElementById('bigi').style.transform).a);
  assert.equal(await zoom(), 1);
  await page.touchscreen.tap(200, 330);
  assert.equal(await zoom(), 2.5);
  await page.touchscreen.tap(200, 330);
  assert.equal(await zoom(), 1);
  assert.deepEqual(page.errors, []);
});

test('the header gives iOS a plain colour for the status bar, so it is not blurred', async t => {
  const page = await openApp(await newContext(t));
  for (const theme of ['light', 'dark']) {
    const header = await page.evaluate(theme => {
      document.documentElement.dataset.theme = theme;
      const { top, width } = document.querySelector('.band').getBoundingClientRect();
      const { position, filter, backgroundColor } = getComputedStyle(document.querySelector('.band'));
      const opaque = !/\/|rgba|transparent/.test(backgroundColor);
      return { top, position, filter, opaque, fullWidth: width === innerWidth };
    }, theme);
    assert.deepEqual(header, { top: 0, position: 'sticky', filter: 'none', opaque: true, fullWidth: true }, theme);
  }
});

test('two uses of full-size pictures take turns', async t => {
  const page = await openApp(await newContext(t));
  await addPhotos(page, 1, { width: 3000, height: 2000 });
  assert.equal(await page.evaluate(() => Darkbox.useFullSize(__app.F[0], () => false)), undefined);
  assert.deepEqual(await page.evaluate(async () => {
    const order = [], frame = __app.F[0];
    const first = await Darkbox.useFullSize(frame);
    const second = Darkbox.useFullSize(frame).then(release => { order.push('second'); return release; });
    await new Promise(resolve => setTimeout(resolve, 300));
    order.push('first done');
    first();
    (await second)();
    return [...order, frame.image.full];
  }), ['first done', 'second', null]);
});

test('exports JPG in full detail, and video', async t => {
  const page = await openApp(await newContext(t));
  await addPhotos(page, 2, { width: 3000, height: 2000, stripes: true });
  await page.evaluate(() => { __app.B.on = 'none'; });
  const [jpg] = await Promise.all([page.waitForEvent('download'), click(page, '#sj')]);
  const { width, contrast } = await page.evaluate(async ([bytes, measure]) =>
    eval(measure)(await createImageBitmap(new Blob([new Uint8Array(bytes)]))), [[...readFileSync(await jpg.path())], `(${measureStripes})`]);
  assert.equal(width, 3000);
  assert.ok(contrast > 40, `one-pixel stripes have a contrast of only ${contrast}`);
  await click(page, '#vres [data-v="1440"]');
  const [video] = await Promise.all([page.waitForEvent('download'), click(page, '#sv')]);
  assert.match(video.suggestedFilename(), /^photo0_develop\.(mp4|webm)$/);
  assert.deepEqual(page.errors, []);
});

test('removed photos are cleaned up', async t => {
  const page = await openApp(await newContext(t));
  await addPhotos(page, 2);
  await relaunch(page);
  const stored = await storedCount(page);
  await removeOpenPhoto(page);
  await relaunch(page);
  assert.equal(await storedCount(page), stored);  // it can still be taken back
  await passThirtyDays(page);
  await relaunch(page);
  await click(page, '#rot');
  await flush(page);
  assert.equal(await deletedCount(page), 0);
  assert.ok(await storedCount(page) < stored);
});

test('a deleted photo can be taken back, and the others keep their numbers', async t => {
  const page = await openApp(await newContext(t));
  await addPhotos(page, 4);
  const numbers = () => page.evaluate(() => __app.F.map(__app.noOf));
  await page.evaluate(() => __app.go(1, 3));
  await removeOpenPhoto(page);
  assert.deepEqual(await numbers(), [1, 3, 4]);
  await page.locator('#toastk').tap();
  assert.deepEqual(await numbers(), [1, 2, 3, 4]);

  await page.evaluate(() => __app.go(1, 3));
  await removeOpenPhoto(page);
  await relaunch(page);
  assert.deepEqual(await numbers(), [1, 3, 4]);
  await openTable(page);
  await page.getByRole('button', { name: /^最近删除/ }).tap();
  await page.locator('.tb-row').tap();
  await page.getByRole('menuitem', { name: '放回去' }).tap();
  await ready(page);
  assert.deepEqual(await numbers(), [1, 2, 3, 4]);
  await relaunch(page);
  assert.deepEqual(await summary(page), { frames: 4, readable: 4, shots: [0], state: 'work', notice: '' });
  assert.equal(await deletedCount(page), 0);
  assert.deepEqual(page.errors, []);
});

test('deleting a roll removes its photos and shots from storage', async t => {
  const page = await openApp(await newContext(t));
  await addPhotos(page, 2);
  await startRoll(page, 2);
  await relaunch(page);
  const deleteOpenRoll = async () => {
    await click(page, '#rollbtn');
    await click(page, '#rollmenu .del');
    await click(page, '#delgo');
    await relaunch(page);
    await passThirtyDays(page);
    await relaunch(page);
  };
  await deleteOpenRoll();
  assert.deepEqual(await summary(page), { frames: 2, readable: 2, shots: [0], state: 'work', notice: '' });
  await deleteOpenRoll();
  assert.deepEqual(await summary(page), { frames: 0, readable: 0, shots: [], state: 'empty', notice: '' });
  await addPhotos(page, 1);
  await flush(page);
  assert.equal(await storedCount(page), 2);   // original and preview
  assert.deepEqual(page.errors, []);
});

test('a new roll can be shot while scans are open', async t => {
  const page = await openApp(await newContext(t));
  await addPhotos(page, 1, { negative: true });
  await startRoll(page, 1);
  assert.deepEqual((await summary(page)).shots, [0, 1]);
});

test('after deleting the last scans a new roll can be loaded', async t => {
  const page = await openApp(await newContext(t));
  await addPhotos(page, 1, { negative: true });
  await click(page, '#rollbtn');
  await click(page, '#rollmenu .del');
  await click(page, '#delgo');
  await page.waitForFunction(() => document.body.dataset.state === 'empty');
  assert.ok(await page.locator('#shootb').isVisible());
});

test('a paired positive survives and can be swapped', async t => {
  const page = await openApp(await newContext(t));
  await addPhotos(page, 1, { negative: true });
  await pairPositive(page);
  await relaunch(page);
  await page.waitForFunction(() => document.getElementById('ownimg').naturalWidth > 0);
  await click(page, '#refs');
  await page.waitForFunction(() => __app.F[0].ref && __app.F[0].image.width === 1800);
  await ready(page);
  await relaunch(page);
  assert.deepEqual(await page.evaluate(() => [__app.F[0].image.width, __app.F[0].ref.image.width]), [1800, 2400]);
  assert.deepEqual(page.errors, []);
});

test('share sheet asks for a second tap when the first no longer counts', async t => {
  const page = await openApp(await newContext(t));
  await addPhotos(page, 1);
  await page.evaluate(() => {
    window.shared = 0;
    navigator.canShare = () => true;
    navigator.share = async () => { if (!shared++) throw new DOMException('', 'NotAllowedError'); };
  });
  await click(page, '#sj');
  await page.waitForSelector('dialog[open]');
  await page.click('dialog[open] .btn');
  await page.waitForFunction(() => document.getElementById('xmsg').textContent.startsWith('已保存'));
  assert.equal(await page.evaluate(() => shared), 2);
  assert.equal(await page.locator('dialog[open]').count(), 0);
});

// ── When things go wrong ───────────────────────────────────────────────────────

test('a half-shot roll can be left, and taken up again after a relaunch', async t => {
  const page = await openApp(await newContext(t));
  await startRoll(page, 2);
  for (const leave of [() => page.locator('#shback').tap(), () => relaunch(page)]) {
    await leave();
    assert.equal(await page.locator('#shootl').textContent(), '继续拍 2/36');
    assert.equal(await page.evaluate(() => document.body.dataset.state), 'empty');
    assert.equal(await page.evaluate(() => { __app.tableOpen(); const { length } = __app.tbI; __app.tableClose(); return length; }), 0, 'its pictures stay hidden');
  }
  await page.locator('#shootb').tap();
  await page.waitForFunction(() => document.body.dataset.state === 'shoot' && document.getElementById('vf').videoWidth > 0);
  await click(page, '#shut');
  await page.waitForFunction(() => __app.rolls[0].shots.length === 3);
  await develop(page);
  assert.equal((await summary(page)).frames, 3);
  assert.deepEqual(page.errors, []);
});

test('in English no Chinese text is left', async t => {
  const page = await openApp(await newContext(t, { locale: 'en-US' }));
  await onEveryScreen(page, async (page, screen) => assert.deepEqual(await page.evaluate(() => {
    const isChinese = text => /[\u3000-\u303f\u4e00-\u9fff\uff00-\uffef]/.test(text) && !['暗盒', '中文'].includes(text.trim());
    const found = [], walker = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT | NodeFilter.SHOW_ELEMENT);
    for (let node = walker.nextNode(); node; node = walker.nextNode()) {
      if (node.nodeType === Node.TEXT_NODE) { if (!node.parentElement.closest('script, style') && isChinese(node.data)) found.push(node.data); }
      else for (const name of ['aria-label', 'title', 'placeholder', 'alt', 'data-tip']) if (isChinese(node.getAttribute(name) || '')) found.push(`${name}: ${node.getAttribute(name)}`);
    }
    return found;
  }), [], screen));
  assert.deepEqual(page.errors, []);
});

test('a failed restore never overwrites the library', async t => {
  const context = await newContext(t), page = await openApp(context);
  await addPhotos(page, 2);
  await flush(page);
  const stored = await storedCount(page);
  await page.close();
  const broken = await context.newPage();
  await broken.route('**/library.js', async route => {
    const body = readFileSync(join(dist, 'library.js'), 'utf8').replace('const STATE_VERSION = 1', 'const STATE_VERSION = 0');
    await route.fulfill({ body, contentType: 'text/javascript' });
  });
  await broken.goto(url);
  await ready(broken);
  assert.match((await summary(broken)).notice, /不会保存/);
  await addPhotos(broken, 1);
  await flush(broken);
  assert.equal(await storedCount(broken), stored);
  await broken.close();
  assert.equal((await summary(await openApp(context))).frames, 2);
});

test('closing the app while developing loses nothing', async t => {
  const context = await newContext(t), page = await openApp(context);
  await startRoll(page, 4);
  await flush(page);
  await page.evaluate(() => { __app.develop(); });
  await page.waitForFunction(() => __app.F.length === 2);
  await page.close();
  const reopened = await openApp(context);
  assert.deepEqual((await summary(reopened)).shots, [4]);
  await develop(reopened);
  await relaunch(reopened);
  assert.deepEqual(await summary(reopened), { frames: 4, readable: 4, shots: [0], state: 'work', notice: '' });
});

test('locking the phone during the rewind does not hold up developing and saving', async t => {
  const context = await newContext(t, { reducedMotion: 'no-preference' }), page = await openApp(context);
  await startRoll(page, 2);
  await page.evaluate(() => {
    __app.develop();
    window.requestAnimationFrame = () => 0;   // what a hidden page gets
    Object.defineProperty(document, 'hidden', { get: () => true });
    document.dispatchEvent(new Event('visibilitychange'));
  });
  await page.waitForFunction(() => __app.rolls[0].state === 'done');
  await flush(page);
  await page.close();
  const reopened = await openApp(context);
  assert.deepEqual(await summary(reopened), { frames: 2, readable: 2, shots: [0], state: 'work', notice: '' });
});

test('two rolls developed shortly after each other are both finished', async t => {
  const page = await openApp(await newContext(t, { reducedMotion: 'no-preference' }));
  await startRoll(page, 2);
  await click(page, '#shback');
  await startRoll(page, 1);
  await page.evaluate(async () => {
    __app.rolls[0].name = 'first';
    __app.develop();
    while (!__app.F.length) await new Promise(resolve => setTimeout(resolve));   // its picture is ready, its rewind still runs
    openRollNamed('first');
    __app.develop();
  });
  await page.waitForFunction(() => __app.rolls.every(roll => roll.state === 'done'));
  await ready(page);
  await relaunch(page);
  assert.equal((await summary(page)).readable, 3);
});

test('the finder stays visible after a shot when motion is reduced', async t => {
  const page = await openApp(await newContext(t));
  await startRoll(page, 1);
  assert.equal(await page.evaluate(() => getComputedStyle(document.getElementById('finder'), '::after').content), 'none');
});

test('camera shots are developed without encoding them again', async t => {
  const page = await openApp(await newContext(t));
  await startRoll(page, 2);
  const shots = await page.evaluate(() => { window.shots = __app.rolls[0].shots; return shots.length; });
  assert.equal(shots, 2);
  await develop(page);
  assert.ok(await page.evaluate(() => __app.F.every((frame, i) => frame.blob === shots[i])));
});

test('a shot still being encoded is developed with the others', async t => {
  const page = await openApp(await newContext(t));
  await startRoll(page, 1);
  await page.evaluate(() => {
    document.getElementById('shut').click();
    document.getElementById('shut').click();
    document.getElementById('dev').click();
    document.getElementById('shut').click();
  });
  await page.waitForFunction(() => __app.rolls.at(-1).state === 'done');
  assert.equal((await summary(page)).frames, 4);
});

test('a shot still being encoded stays on its roll when another one is opened', async t => {
  const page = await openApp(await newContext(t));
  await addPhotos(page, 1);
  await page.evaluate(() => { __app.rolls[0].name = 'photos'; });
  await startRoll(page, 0);
  const shootAndLeave = () => page.evaluate(() => {
    document.getElementById('shut').click();
    document.getElementById('dev').click();
    openRollNamed('photos');
  });
  await shootAndLeave();
  await page.waitForFunction(() => __app.rolls[1].shots.length === 1);
  await flush(page);
  await relaunch(page);
  assert.deepEqual((await summary(page)).shots, [0, 1]);
  await page.evaluate(() => openRollNamed(__app.rolls[1].name));
  await page.waitForFunction(() => document.getElementById('vf').videoWidth > 0);
  await shootAndLeave();
  await page.waitForFunction(() => __app.rolls[1].shots.length === 2);
  await page.evaluate(() => openRollNamed(__app.rolls[1].name));
  await develop(page);
  assert.equal((await summary(page)).frames, 3);
  assert.deepEqual(page.errors, []);
});

test('each shot keeps the exposure compensation it was taken with, also after a relaunch', async t => {
  const page = await openApp(await newContext(t));
  await startRoll(page, 1);
  await page.locator('#ec .wheel').tap({ position: { x: 45, y: 15 } });   // its right half
  await page.evaluate(() => {
    document.getElementById('shut').click();
    document.getElementById('ec').dispatchEvent(new KeyboardEvent('keydown', { key: 'ArrowRight' }));   // before it is encoded
  });
  await page.waitForFunction(() => __app.rolls[0].shots.length === 2);
  await relaunch(page);
  assert.equal(await page.locator('#ecv').textContent(), '+0.7');
  await develop(page);
  assert.deepEqual(await page.evaluate(() => __app.F.map(frame => frame.sim.ev)), [.5, .8]);
});

test('the camera is tried again for each new roll', async t => {
  const page = await openApp(await newContext(t));
  await page.evaluate(() => {
    const devices = navigator.mediaDevices, original = devices.getUserMedia.bind(devices);
    devices.getUserMedia = async () => { devices.getUserMedia = original; throw new Error('camera in use'); };
    __app.openNew('shoot');
  });
  await click(page, '#nrgo');
  await page.waitForFunction(() => document.body.dataset.cam === 'off');
  await startRoll(page, 1);
});

test('nothing else can be touched while a video is saved', async t => {
  const page = await openApp(await newContext(t));
  await addPhotos(page, 1);
  await page.evaluate(() => { __app.setTab('export'); document.querySelector('#xk [data-v=vid]').click(); });
  await click(page, '#sv');
  assert.ok(await page.evaluate(() => !!document.getElementById('rollbtn').closest('[inert]') && !document.getElementById('cancel').closest('[inert]')));
  await page.waitForFunction(() => document.body.dataset.export === 'done', null, { timeout: 30000 });
  assert.ok(await page.evaluate(() => !document.querySelector('[inert] #rollbtn')));
});

test('changing the paper of a developed roll is kept', async t => {
  const page = await openApp(await newContext(t));
  await startRoll(page, 1);
  await develop(page);
  await click(page, '#spaper [data-v=kodak_2383]');
  await relaunch(page);
  assert.deepEqual(await page.evaluate(() => [__app.rolls.at(-1).paper, __app.F[0].sim.paper]), ['kodak_2383', 'kodak_2383']);
});

test('shots that fail to develop can always be developed later', async t => {
  const page = await openApp(await newContext(t));
  const failOn = (...calls) => page.evaluate(calls => {
    const original = window.createImageBitmap; let count = 0;
    window.createImageBitmap = (...args) => calls.includes(++count) ? Promise.reject(new Error('out of memory')) : original(...args);
  }, calls);
  await startRoll(page, 3);
  await failOn(1, 2, 3);
  await page.evaluate(() => __app.develop());
  await relaunch(page);
  assert.deepEqual((await summary(page)).shots, [3]);

  await failOn(2);
  await page.evaluate(() => __app.develop());
  await flush(page);
  assert.match((await summary(page)).notice, /1 张没有冲出来/);
  await relaunch(page);
  assert.deepEqual({ ...await summary(page) }, { frames: 2, readable: 2, shots: [0, 1], state: 'work', notice: '' });

  await click(page, '#rollmenu .live');
  await develop(page);
  assert.deepEqual({ ...await summary(page) }, { frames: 3, readable: 3, shots: [0, 0], state: 'work', notice: '' });
});

test('developing while storage is full keeps the shots', async t => {
  const page = await openApp(await newContext(t));
  await startRoll(page, 2);
  await flush(page);
  await fillStorage(page);
  await page.evaluate(() => __app.develop());
  await relaunch(page);
  assert.deepEqual((await summary(page)).shots, [2]);
  await develop(page);
  assert.equal((await summary(page)).frames, 2);
});

test('an unreadable photo can be removed and does not hide the others', async t => {
  const page = await openApp(await newContext(t));
  await addPhotos(page, 2);
  await flush(page);
  await deleteStored(page, 'original', 'preview');
  await relaunch(page);
  assert.equal((await summary(page)).state, 'work');
  const message = () => page.evaluate(() => document.getElementById('msg').textContent);
  assert.match(await message(), /读不出来/);
  await click(page, '#cv');
  await page.waitForFunction(() => !document.getElementById('big').open);
  assert.match(await message(), /读不出来/);
  assert.deepEqual(page.errors, []);
  await removeOpenPhoto(page);
  await relaunch(page);
  assert.equal((await summary(page)).frames, 1);
});

// Makes every photo take a moment to load after the next launch.
const slowDownDecoding = page => page.addInitScript(() => {
  const decode = Image.prototype.decode;
  Image.prototype.decode = async function () { await decode.call(this); await new Promise(resolve => setTimeout(resolve, 800)); };
});

test('a deleted roll is gone even while the next one loads', async t => {
  const page = await openApp(await newContext(t));
  await addPhotos(page, 1);
  await startRoll(page, 1);
  await slowDownDecoding(page);
  await relaunch(page);
  const rollsInMenu = await page.evaluate(() => {
    document.querySelector('#rollbtn').click();
    document.querySelector('#rollmenu .del').click();
    document.querySelector('#delgo').click();
    return document.querySelectorAll('#rollmenu [role=menuitemradio]').length;
  });
  assert.equal(rollsInMenu, 1);
  await ready(page);
  assert.equal((await summary(page)).state, 'work');
});

test('a roll cannot be deleted during an import', async t => {
  const page = await openApp(await newContext(t));
  await addPhotos(page, 1);
  await page.evaluate(() => { window.importing = __app.addFiles([new File([__app.F[0].blob], 'again.jpg', { type: 'image/jpeg' })], 'photo'); });
  await click(page, '#rollbtn');
  assert.equal(await page.locator('#rollmenu .del').count(), 0);
  await page.evaluate(() => importing);
  await click(page, '#rollbtn');
  await click(page, '#rollbtn');
  assert.equal(await page.locator('#rollmenu .del').count(), 1);
});

test('a slow photo does not undo switching to another roll', async t => {
  const page = await openApp(await newContext(t));
  await addPhotos(page, 1);
  await addPhotos(page, 1, { negative: true });
  await slowDownDecoding(page);
  await flush(page);
  await page.reload();
  await page.waitForFunction(() => self.Darkbox?.isOpen);
  await page.evaluate(() => openRollNamed('PORTRA 400'));
  await page.waitForTimeout(2500);
  assert.equal(await page.evaluate(() => document.body.dataset.kind), 'digital');
});

test('swapping a pair while storage is full keeps the negative', async t => {
  const page = await openApp(await newContext(t));
  await addPhotos(page, 1, { negative: true });
  await pairPositive(page);
  await relaunch(page);
  await fillStorage(page);
  await click(page, '#refs');
  await page.waitForFunction(() => __app.F[0].ref && __app.F[0].image.width === 1800);
  await relaunch(page);
  await click(page, '#rot');
  await relaunch(page);
  await page.waitForFunction(() => Darkbox.isReady(__app.F[0]));
  assert.deepEqual(await page.evaluate(() => [__app.F[0].image.width, __app.F[0].ref.image.width]), [1800, 2400]);
});

test('a pair that fails to swap stays as it was', async t => {
  const page = await openApp(await newContext(t));
  await addPhotos(page, 1, { negative: true });
  await pairPositive(page);
  await page.evaluate(() => { URL.createObjectURL = (original => { let count = 0; return blob => { if (++count === 3) throw new Error('out of memory'); return original.call(URL, blob); }; })(URL.createObjectURL); });
  await click(page, '#refs');
  await page.waitForFunction(() => document.getElementById('msg').textContent === '对调失败');
  await page.waitForFunction(() => Darkbox.isReady(__app.F[0]));
  assert.deepEqual(await page.evaluate(() => [__app.F[0].image.width, __app.F[0].ref.image.width]), [2400, 1800]);
});

test('lost previews are rebuilt from the originals', async t => {
  const page = await openApp(await newContext(t));
  await addPhotos(page, 2);
  await flush(page);
  await deleteStored(page, 'preview');
  await relaunch(page);
  await page.waitForFunction(() => __app.F.every(Darkbox.isReady));
});

test('a photo without a preview is refused', async t => {
  const page = await openApp(await newContext(t));
  await addPhotos(page, 1);
  await page.evaluate(() => {
    const toBlob = HTMLCanvasElement.prototype.toBlob;
    HTMLCanvasElement.prototype.toBlob = function (callback, ...rest) { this.width === 1280 ? callback(null) : toBlob.call(this, callback, ...rest); };
  });
  await addPhotos(page, 1);
  assert.equal((await summary(page)).frames, 1);
});

test('saving recovers when the database connection is lost', async t => {
  const page = await openApp(await newContext(t));
  await page.evaluate(() => {
    const original = IDBDatabase.prototype.transaction; let failures = 1;
    IDBDatabase.prototype.transaction = function (...args) { if (failures-- > 0) this.close(); return original.apply(this, args); };
  });
  await addPhotos(page, 1);
  await relaunch(page);
  assert.equal((await summary(page)).frames, 1);
});

test('running out of space is visible while shooting, and saving resumes', async t => {
  const page = await openApp(await newContext(t));
  await fillStorage(page);
  await startRoll(page, 1);
  await flush(page);
  assert.match((await summary(page)).notice, /空间不够/);
  await page.evaluate(() => { full = false; });
  await flush(page);
  assert.equal((await summary(page)).notice, '');
  await relaunch(page);
  assert.deepEqual((await summary(page)).shots, [1]);
});

test('only the newest window saves', async t => {
  const context = await newContext(t), first = await openApp(context);
  await addPhotos(first, 1);
  await flush(first);
  const second = await openApp(context);
  await addPhotos(second, 1);
  await flush(second);
  await first.evaluate(() => document.getElementById('rot').click());
  await flush(first);
  assert.match((await summary(first)).notice, /另一个窗口/);
  await relaunch(second);
  assert.equal((await summary(second)).frames, 2);
});

test('many photos stay within the texture budget', async t => {
  const page = await openApp(await newContext(t));
  await addPhotos(page, 60, { width: 1600, height: 1200 });
  const measure = () => page.evaluate(() => __app.F.reduce((sum, { image: i }) => sum + (i.texture ? i.previewWidth * i.previewHeight * 4 : 0), 0) / 2 ** 20);
  assert.ok(await measure() <= 160);
  await relaunch(page);
  await page.waitForFunction(() => [...document.querySelectorAll('#thumbs .frame canvas')].every(c => c.width === 168));
  assert.ok(await measure() <= 160);
  assert.equal(await page.evaluate(() => __app.F.filter(x => x.blob).length), 60);
});

test('a small photo in a large window does not hang', async t => {
  const page = await openApp(await newContext(t, { ...devices['Desktop Chrome'], viewport: { width: 1728, height: 1000 }, deviceScaleFactor: 2 }));
  await addPhotos(page, 1, { width: 1440, height: 1080 });
  await relaunch(page);
  assert.equal((await summary(page)).readable, 1);
});

test('an update replaces an untouched page at once, and is offered on a used one', async t => {
  const page = await openApp(await newContext(t, { serviceWorkers: 'allow' }));
  t.after(() => { for (const path in overrides) delete overrides[path]; });
  await page.waitForFunction(() => navigator.serviceWorker.controller);
  await page.reload(); await ready(page);
  const publish = version => {
    overrides['share.js'] = `${readFileSync(join(dist, 'share.js'), 'utf8')}\nself.publishedVersion = ${version};`;
    const hash = createHash('sha256').update(overrides['share.js']).digest('hex');
    overrides['sw.js'] = readFileSync(join(dist, 'sw.js'), 'utf8').replace(/("share\.js":")[0-9a-f]+/, `$1${hash}`);
    return page.evaluate(() => { navigator.serviceWorker.ready.then(registration => registration.update()); });
  };
  // Playwright's own scripts count as use, so say that nobody has touched the page yet.
  await page.evaluate(() => Object.defineProperty(navigator, 'userActivation', { value: { hasBeenActive: false } }));
  await publish(1);
  await page.waitForFunction(() => self.publishedVersion === 1);
  await ready(page);
  await page.locator('.band').tap();
  await publish(2);
  await page.getByRole('button', { name: '重新载入' }).tap();
  await page.waitForFunction(() => self.publishedVersion === 2);
});

test('works offline, repairs its cache, and rejects a stale file during an update', async t => {
  const page = await openApp(await newContext(t, { serviceWorkers: 'allow' }));
  t.after(() => { for (const path in overrides) delete overrides[path]; });
  const cached = () => page.evaluate(async () => (await (await caches.open('darkbox')).keys()).length);
  const total = Object.keys(JSON.parse(readFileSync(join(dist, 'sw.js'), 'utf8').match(/FILES = ({.*});/)[1])).length;
  await page.evaluate(() => navigator.serviceWorker.ready);
  assert.equal(await cached(), total);

  await page.evaluate(async () => { const cache = await caches.open('darkbox'); for (const key of await cache.keys()) if (key.url.includes('engine.js')) await cache.delete(key); });
  await page.reload(); await ready(page);
  assert.equal(await cached(), total);

  await page.context().setOffline(true);
  await page.reload(); await ready(page);
  await addPhotos(page, 1);
  await page.context().setOffline(false);

  // sw.js announces a new notice.js, but the server still sends the old one.
  overrides['sw.js'] = readFileSync(join(dist, 'sw.js'), 'utf8').replace(/("notice\.js":")[0-9a-f]+/, `$1${'0'.repeat(64)}`);
  const outcome = await page.evaluate(async () => {
    const registration = await navigator.serviceWorker.ready;
    const installing = new Promise(resolve => { registration.onupdatefound = () => resolve(registration.installing); });
    registration.update();
    const worker = await installing;
    return new Promise(resolve => { worker.onstatechange = () => resolve(worker.state); });
  });
  assert.equal(outcome, 'redundant');
  await relaunch(page);
  assert.equal((await summary(page)).frames, 1);
});

test('no motion holds up the camera: shots count while the roll is still being loaded, and developing ends', async t => {
  const page = await openApp(await newContext(t, { reducedMotion: 'no-preference' }));
  await page.evaluate(() => __app.openNew('shoot'));
  await page.evaluate(() => document.getElementById('nrgo').click());
  await page.waitForFunction(() => document.body.dataset.ld && document.getElementById('vf').videoWidth > 0);
  await click(page, '#shut');
  assert.equal(await page.evaluate(() => document.body.dataset.ld), undefined, 'the shutter ends the loading scene');
  await page.waitForFunction(() => __app.rolls.at(-1).shots.length === 1);
  // A phone locked during developing stops all animation frames.
  await page.evaluate(() => { window.requestAnimationFrame = () => 0; document.getElementById('dev').click(); });
  await page.waitForFunction(() => __app.rolls.at(-1).state === 'done');
  assert.equal(await page.evaluate(() => document.querySelectorAll('.ld-box, #rwout canvas').length), 0, 'nothing is left behind');
  assert.deepEqual(page.errors, []);
});

test('opening another roll while one is being developed leaves its picture alone', async t => {
  const page = await openApp(await newContext(t, { reducedMotion: 'no-preference' }));
  await addPhotos(page, 1);
  await startRoll(page, 3);
  // the canvas is the open picture's only while the roll is still being developed, so both are read at once
  const look = () => page.evaluate(() => {
    const { width, height } = document.getElementById('cv');
    return { developing: __app.rolls.at(-1).state === 'developing', size: `${width}x${height}` };
  });
  await click(page, '#dev');
  await page.waitForFunction(() => document.body.dataset.shot === 'dev');
  await page.evaluate(() => openRollNamed(__app.rolls[0].name));
  await page.waitForFunction(() => document.body.dataset.state === 'work');
  const first = await look();
  for (let now = first; now.developing; now = await look()) assert.equal(now.size, first.size);
  assert.equal(await page.evaluate(() => __app.F.length), 4);
});

test('a shot right after a step of the exposure wheel keeps the new value', async t => {
  const page = await openApp(await newContext(t, { reducedMotion: 'no-preference' }));
  await startRoll(page, 0);
  await page.evaluate(() => {
    for (let n = 0; n < 2; n++) document.getElementById('ec').dispatchEvent(new KeyboardEvent('keydown', { key: 'ArrowRight' }));
    document.getElementById('shut').click();
  });
  await page.waitForFunction(() => __app.rolls.at(-1).shots.length === 1);
  assert.equal(await page.evaluate(() => __app.rolls.at(-1).shots[0].ec), .7);
});

test('the exposure wheel runs on when thrown and rests in a stop within its range', async t => {
  const page = await openApp(await newContext(t, { reducedMotion: 'no-preference' }));
  await startRoll(page, 0);
  const wheel = await page.locator('#ec .wheel').boundingBox(), touch = await page.context().newCDPSession(page);
  const send = (type, x) => touch.send('Input.dispatchTouchEvent', { type, touchPoints: x === undefined ? [] : [{ x, y: wheel.y + wheel.height / 2 }] });
  await send('touchStart', wheel.x + 4);
  for (const moved of [15, 40, 90]) await send('touchMove', wheel.x + 4 + moved);
  await send('touchEnd');
  await page.waitForFunction(() => document.querySelector('#ec .wheel').style.backgroundPositionX === '48px');
  assert.equal(await page.textContent('#ecv'), '+1.0');
  await page.locator('#ecv').tap();
  await page.waitForFunction(() => document.querySelector('#ec .wheel').style.backgroundPositionX === '0px');
  assert.equal(await page.textContent('#ecv'), '±0');
});
