// Sharing a wall as a link and as a picture, and opening someone else's.

import { after, before, test } from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { ID0, album, axePath, chromium, openApp, restore, serve } from './harness.mjs';

let server;
let browser;
before(async () => { server = await serve(); browser = await chromium.launch(); });
after(async () => { await browser.close(); server.close(); });

const wall = Array.from({ length: 12 }, (_, i) => album(i, { note: 'a private note' }));
const link = (ids, more = '') => `${server.url}#wall=${ids.map((i) => (ID0 + i).toString(36)).join('-')}&from=it${more}`;

async function open(t, address = server.url, library = [], options) {
  const opened = await openApp(browser, server.url, options);
  t.after(() => opened.context.close());
  if (library.length) { await opened.page.goto(server.url); await restore(opened.page, library); await opened.page.waitForTimeout(400); }
  await opened.page.goto('about:blank');
  await opened.page.goto(address);
  return opened;
}
const titleOf = (page) => page.locator('#i-title').textContent();
const saved = (page) => page.evaluate(() => new Promise((ok) => {
  indexedDB.open('spinwall').onsuccess = (e) => {
    e.target.result.transaction('kv').objectStore('kv').get('library').onsuccess = (r) => ok(r.target.result || []);
  };
}));
const axe = async (page) => {
  await page.addScriptTag({ path: axePath });
  return page.evaluate(async () => (await axe.run(document)).violations.map((v) => `${v.id}: ${v.nodes.map((n) => n.target).join(' ')}`));
};

test('a wall shared as a link opens on another device', async (t) => {
  const { page, context, errors } = await open(t, server.url, wall);
  await context.grantPermissions(['clipboard-read', 'clipboard-write']);
  await page.click('#btn-share');
  await page.fill('#share-name', 'Ada');
  await page.check('#share-stars');
  await page.waitForTimeout(350);
  await page.click('#share-copy-link');
  const url = await page.evaluate(() => navigator.clipboard.readText());
  assert.ok(!/private|note|2026/.test(url));

  const friend = await open(t, url);
  await friend.page.waitForSelector('.cover');
  assert.equal(await friend.page.locator('#visit-title').textContent(), 'Ada’s wall');
  assert.equal(await friend.page.locator('.cover').count(), 12);
  assert.equal(await titleOf(friend.page), 'Salt Hours');
  await friend.page.click('.nav-btn.next');
  assert.match(await friend.page.locator('#i-theirs').textContent(), /^Ada gave it 3 stars/);
  assert.equal(await friend.page.locator('#i-note').isVisible(), false);
  assert.equal(friend.net.requests.length, 1); // twelve albums, one question to the catalogue
  assert.deepEqual([...errors, ...friend.errors], []);
});

test('opening a shared wall leaves your own alone', async (t) => {
  const { page } = await open(t, link([5, 1, 20, 21]), wall);
  await page.waitForSelector('.cover');
  assert.equal(await page.locator('#visit-title').textContent(), 'A wall of albums');
  assert.equal(await page.locator('#visit-note').textContent(), '4 albums · 2 you also have');
  assert.match(await page.locator('#i-theirs').textContent(), /on your wall too/);
  await page.locator('.cover.center .front').focus();
  await page.keyboard.press('End');
  await page.click('#i-keep');
  await page.waitForFunction(() => document.querySelector('#i-keep').textContent === 'Added');
  await page.waitForTimeout(400);
  const library = await saved(page);
  assert.equal(library.length, 13);
  assert.equal(library.find((a) => a.title === 'Dust & Honey').shelf, 'queue');
  await page.click('#visit-leave');
  assert.equal(new URL(page.url()).hash, '');
  assert.equal(await page.locator('.cover').count(), 12);
  assert.equal(await page.locator('#btn-add').isVisible(), true);
  await page.reload();
  await page.waitForSelector('.cover');
  assert.equal(await page.locator('.cover').count(), 12);
});

test('the songs of a shared album are asked for when its cover is turned', async (t) => {
  const { page, net } = await open(t, link([3, 4]));
  await page.locator('.cover.center .front').focus();
  net.itunes = false;
  await page.keyboard.press('Enter');
  await page.waitForFunction(() => /Couldn’t load the songs/.test(document.querySelector('.cover.center .back').textContent));
  net.itunes = true;
  await page.keyboard.press('Escape');
  await page.keyboard.press('Enter');
  await page.waitForSelector('.cover.center [data-play]');
  assert.equal(await page.locator('.cover.center [data-play]').count(), 8);
});

test('no connection, a cut link and an unknown album are each explained', async (t) => {
  const { page, net, errors } = await open(t, link([2, 900]));
  await page.waitForSelector('.cover');
  assert.equal(await page.locator('#visit-note').textContent(), '1 album · 1 not in Apple’s catalogue here');
  net.itunes = false;
  await page.evaluate((h) => { location.hash = h; }, new URL(link([6, 7])).hash);
  await page.locator('#visit-retry').waitFor();
  net.itunes = true;
  await page.click('#visit-retry');
  await page.waitForSelector('.cover');
  assert.equal(await page.locator('.cover').count(), 2);
  await page.evaluate(() => { location.hash = 'wall='; });
  await page.waitForFunction(() => /damaged/.test(document.querySelector('#visit-title').textContent));
  await page.click('#visit-leave');
  assert.equal(await page.locator('#empty').isVisible(), true);
  assert.deepEqual(errors, []);
});

test('a name in a link is only ever text', async (t) => {
  const { page } = await open(t, link([1], `&name=${encodeURIComponent('<img src=x onerror=a>')}`));
  await page.waitForSelector('.cover');
  assert.equal(await page.locator('#visit-title').textContent(), '<img src=x onerror=a>’s wall');
  assert.equal(await page.locator('#visit img').count(), 0);
});

test('the picture is saved in both shapes, with its description', async (t) => {
  const { page } = await open(t, server.url, wall);
  await page.click('.nav-btn.next');
  await page.click('#btn-share');
  for (const [format, height] of [['post', 1350], ['story', 1920]]) {
    await page.click(`[data-format="${format}"]`);
    await page.waitForSelector(`#share-preview[data-format="${format}"]`);
    const [file] = await Promise.all([page.waitForEvent('download'), page.click('#share-save-picture')]);
    assert.match(file.suggestedFilename(), new RegExp(`^Spinwall ${format} .*\\.png$`));
    const png = await readFile(await file.path());
    assert.deepEqual([png.readUInt32BE(16), png.readUInt32BE(20)], [1080, height]);
  }
  assert.match(await page.locator('#share-preview').getAttribute('alt'), /^A wall of albums: 12 album covers\. In the centre, Paper Trams by The Night Porters\./);
});

test('the share menu of the device gets the link and the picture', async (t) => {
  const { page, context } = await openApp(browser, server.url);
  t.after(() => context.close());
  await page.addInitScript(() => {
    window.sent = [];
    navigator.share = async (data) => { window.sent.push(data.url || data.files[0].name); };
    navigator.canShare = () => true;
  });
  await page.goto(server.url);
  await restore(page, wall);
  await page.click('#btn-share');
  await page.click('#share-send-link');
  await page.waitForSelector('#share-send-picture[aria-disabled="false"]');
  await page.click('#share-send-picture');
  const sent = await page.evaluate(() => window.sent);
  assert.match(sent[0], /#wall=/);
  assert.match(sent[1], /\.png$/);
});

test('axe finds nothing on the share sheet and on a shared wall', async (t) => {
  for (const viewport of [{ width: 1280, height: 900 }, { width: 390, height: 844 }]) {
    const { page } = await open(t, server.url, wall, { viewport });
    await page.click('#btn-share');
    await page.waitForSelector('#share-preview[data-format]');
    assert.deepEqual(await axe(page), []);
    const friend = await open(t, link([1, 2, 3], '&name=Ada&stars=345'), [], { viewport });
    await friend.page.waitForSelector('.cover');
    assert.deepEqual(await axe(friend.page), []);
  }
});
