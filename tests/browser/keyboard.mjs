// Can the app be used without a mouse, and does a screen reader find what is on screen?
// Run with: npm install --no-save playwright axe-core && node --test tests/browser/*.mjs

import { after, before, test } from 'node:test';
import assert from 'node:assert/strict';
import { album, axePath, backup, chromium, openApp, restore, serve } from './harness.mjs';

let server;
let browser;
before(async () => { server = await serve(); browser = await chromium.launch(); });
after(async () => { await browser.close(); server.close(); });

const wall = Array.from({ length: 12 }, (_, i) => album(i));

async function app(t, library = wall, options) {
  const opened = await openApp(browser, server.url, options);
  t.after(() => opened.context.close());
  await opened.page.goto(server.url);
  if (library.length) await restore(opened.page, library);
  return opened;
}

const violations = (page) => page.evaluate(async () => {
  const { violations: found } = await axe.run(document, { runOnly: ['wcag2a', 'wcag2aa', 'wcag21a', 'wcag21aa', 'wcag22aa', 'best-practice'] });
  return found.map((v) => `${v.id}: ${v.nodes.slice(0, 3).map((n) => n.target.join(' ')).join(' | ')}`);
});
const focused = (page) => page.evaluate(() => {
  const el = document.activeElement;
  return el === document.body ? 'nothing' : (el.getAttribute('aria-label') || el.textContent.trim() || el.id);
});
const centred = (page) => page.locator('#i-title').textContent();

test('axe finds nothing on any screen', async (t) => {
  for (const viewport of [{ width: 1280, height: 900 }, { width: 390, height: 844 }]) {
    const { page } = await app(t, [], { viewport });
    await page.addScriptTag({ path: axePath });
    const seen = {};
    const look = async (name) => { const v = await violations(page); if (v.length) seen[name] = v; };
    await look('empty');
    await restore(page, wall);
    await look('wall');
    await page.click('#i-flip');
    await look('back of the cover');
    await page.click('#btn-settings');
    await look('settings');
    await page.click('#settings-sheet [data-close]');
    await page.click('#btn-add');
    await page.fill('#search-input', 'quartet');
    await page.waitForSelector('[data-add]');
    await look('search results');
    assert.deepEqual(seen, {}, `at ${viewport.width} px`);
  }
});

test('arrow keys move the wall and the focus together, to both ends', async (t) => {
  const { page } = await app(t);
  await page.focus('#btn-add');
  for (let i = 0; i < 12 && !(await focused(page)).startsWith('Salt Hours'); i++) await page.keyboard.press('Tab');
  assert.match(await focused(page), /^Salt Hours by Marea Lunga/);
  await page.keyboard.press('ArrowRight');
  assert.match(await focused(page), /^Paper Trams by The Night Porters/);
  assert.equal(await centred(page), 'Paper Trams');
  await page.keyboard.press('End');
  assert.match(await focused(page), /^Velvet Arithmetic/);
  assert.equal(await centred(page), 'Velvet Arithmetic');
  await page.keyboard.press('Home');
  assert.match(await focused(page), /^Salt Hours/);
});

test('with the gliding motion on, the focus still lands on the last cover', async (t) => {
  const { page } = await app(t, wall, { reducedMotion: 'no-preference' });
  await page.locator('.cover.center .front').focus();
  await page.keyboard.press('End');
  await page.waitForFunction(() => document.querySelector('#i-title').textContent === 'Velvet Arithmetic');
  assert.match(await focused(page), /^Velvet Arithmetic/);
});

test('Enter turns the cover, the songs are reachable, Escape goes back to it', async (t) => {
  const { page } = await app(t);
  await page.locator('.cover.center .front').focus();
  await page.keyboard.press('Enter');
  assert.match(await focused(page), /^Turn back to the cover of Salt Hours/);
  await page.keyboard.press('Tab');
  assert.match(await focused(page), /Play a 30-second preview of Opening Hours/);
  await page.keyboard.press('Escape');
  assert.equal(await page.locator('.cover.flipped').count(), 0);
  assert.match(await focused(page), /^Salt Hours/);
});

test('the side of the cover that is turned away cannot be reached', async (t) => {
  const { page } = await app(t);
  const tabStops = async () => {
    const stops = [];
    await page.evaluate(() => document.activeElement.blur());
    for (let i = 0; i < 60; i++) {
      await page.keyboard.press('Tab');
      const now = await focused(page);
      if (now === 'nothing') break;
      stops.push(now);
    }
    return stops;
  };
  await page.click('#i-flip');
  assert.ok(!(await tabStops()).some((s) => s.startsWith('Salt Hours')));
  await page.click('#i-flip');
  assert.ok(!(await tabStops()).some((s) => /preview of|Turn back/.test(s)));
});

test('the songs are exposed as buttons to a screen reader', async (t) => {
  const { page } = await app(t);
  await page.click('#i-flip');
  const session = await page.context().newCDPSession(page);
  const { nodes } = await session.send('Accessibility.getFullAXTree');
  const byId = new Map(nodes.map((n) => [n.nodeId, n]));
  const song = nodes.find((n) => !n.ignored && n.role?.value === 'button' && /^Play a 30-second preview of Blue Kettle/.test(n.name?.value));
  assert.ok(song);
  for (let n = song; n; n = byId.get(n.parentId)) assert.notEqual(n.role?.value, 'option');
});

test('a click made by assistive technology works like a tap', async (t) => {
  const { page } = await app(t);
  await page.evaluate(() => document.querySelectorAll('.cover .front')[2].click());
  assert.equal(await centred(page), 'Low Orange Sun');
  await page.evaluate(() => document.querySelectorAll('.cover .front')[2].click());
  assert.equal(await page.locator('.cover.flipped').count(), 1);
});

test('mouse: tap a side cover, tap to turn, drag to browse', async (t) => {
  const { page } = await app(t);
  const box = await page.locator('.cover.center').boundingBox();
  const [x, y] = [box.x + box.width / 2, box.y + box.height / 2];
  await page.mouse.click(x + box.width * 0.75, y);
  assert.notEqual(await centred(page), 'Salt Hours');
  await page.locator('.nav-btn.prev').click();
  await page.mouse.click(x, y);
  assert.equal(await page.locator('.cover.flipped').count(), 1);
  await page.locator('.cover.center .back-head').click();
  assert.equal(await page.locator('.cover.flipped').count(), 0);
  await page.mouse.move(x, y);
  await page.mouse.down();
  await page.mouse.move(x - box.width, y, { steps: 6 });
  await page.waitForTimeout(150);
  await page.mouse.up();
  assert.notEqual(await centred(page), 'Salt Hours');
  assert.equal(await page.locator('.cover.flipped').count(), 0);
  await page.keyboard.press('Enter'); // straight after a drag
  assert.equal(await page.locator('.cover.flipped').count(), 1);
});

test('touch: tap to turn the cover, tap a song, turn it back', async (t) => {
  const { page } = await app(t, wall, { viewport: { width: 390, height: 844 }, hasTouch: true, isMobile: true });
  await page.locator('.cover.center').tap();
  assert.equal(await page.locator('.cover.flipped').count(), 1);
  await page.locator('[data-play="1"]').tap();
  assert.equal(await page.locator('#now-playing .np-text').textContent(), 'The Long Corridor');
  await page.locator('.cover.center .back-head').tap();
  assert.equal(await page.locator('.cover.flipped').count(), 0);
});

test('stars and lists follow the arrow keys', async (t) => {
  const { page } = await app(t, [...wall, album(13, { shelf: 'queue' })]);
  await page.locator('#i-stars [tabindex="0"]').focus();
  await page.keyboard.press('ArrowRight');
  await page.keyboard.press('ArrowRight');
  assert.equal(await page.locator('#i-stars [aria-checked="true"]').getAttribute('aria-label'), '2 stars');
  assert.equal(await focused(page), '2 stars');
  await page.locator('#shelf-switch [aria-selected="true"]').focus();
  await page.keyboard.press('ArrowRight');
  assert.equal(await centred(page), 'North Pier');
  assert.match(await focused(page), /^To listen/);
});

test('the file buttons work from the keyboard', async (t) => {
  const { page } = await app(t);
  await page.click('#btn-settings');
  for (const [id, name] of [['#spotify-file', /Import/], ['#import-file', /Open/]]) {
    await page.focus(id);
    assert.equal(await page.evaluate(() => document.activeElement.type), 'file');
    assert.match(await page.locator(id).evaluate((el) => el.getAttribute('aria-label') || el.labels[0].textContent), name);
  }
});

test('the focus is never dropped when what had it goes away', async (t) => {
  const { page } = await app(t, wall.slice(0, 2));
  await page.locator('.nav-btn.next').focus();
  await page.keyboard.press('Enter');
  assert.match(await focused(page), /^Paper Trams/); // the last cover: "next" is gone
  page.on('dialog', (d) => d.accept());
  await page.locator('#i-remove').focus();
  await page.keyboard.press('Enter');
  assert.equal(await centred(page), 'Salt Hours');
  await page.locator('#i-remove').focus();
  await page.keyboard.press('Enter');
  assert.equal(await focused(page), 'Add your first album');
  await page.keyboard.press('Enter');
  await page.fill('#search-input', 'copper');
  await page.locator('[data-add]').focus();
  await page.keyboard.press('Enter');
  await page.waitForFunction(() => document.querySelectorAll('.cover').length === 1);
  assert.equal(await focused(page), 'Added: Copper');
  await page.keyboard.press('Escape');
  await page.waitForFunction(() => document.activeElement.matches('.front'));
  assert.match(await focused(page), /^Copper by June Okafor/);
});

test('song links that arrive late do not take the focus away', async (t) => {
  const old = wall.map((a) => ({ ...a, tracks: a.tracks.map(({ preview, ...rest }) => rest) }));
  const { page } = await app(t, old);
  await page.locator('.cover.center .front').focus();
  await page.keyboard.press('Enter');
  await page.waitForSelector('.cover.center [data-play]');
  assert.match(await focused(page), /^Turn back to the cover of Salt Hours/);
});

test('messages reach a screen reader, also while a sheet is open', async (t) => {
  const { page } = await app(t);
  await page.click('#btn-add');
  await page.fill('#search-input', 'quartet');
  await page.waitForSelector('[data-add]');
  const said = () => page.evaluate(() => [...document.querySelectorAll('dialog[open] [role="status"]')].map((e) => e.textContent).join(' '));
  assert.match(await said(), /\d+ albums? found/);
  await page.locator('[data-add]:not([aria-disabled="true"])').first().click();
  await page.waitForFunction(() => /Added “/.test(document.querySelector('dialog[open] [role="status"]').textContent));
});

test('a damaged file is refused with a message', async (t) => {
  const { page, errors } = await app(t);
  await page.setInputFiles('#import-file', { ...backup([]), buffer: Buffer.from('{') });
  await page.waitForFunction(() => /isn’t a Spinwall backup/.test(document.querySelector('#toast').textContent));
  assert.deepEqual(errors, []);
});
