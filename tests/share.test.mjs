import { test } from 'node:test';
import assert from 'node:assert/strict';
import { MAX_ALBUMS, cleanName, describePicture, readLink, wallTitle, writeLink } from '../js/share.js';

const BASE = 'https://example.org/spinwall/';
const albums = [
  { itunesId: 1440857000, title: 'Salt Hours', artist: 'Marea Lunga', rating: 5, note: 'private words' },
  { itunesId: 7, title: 'Paper Trams', artist: 'The Night Porters', rating: 0, listenedOn: '2026-01-02' },
  { itunesId: 1440857002, title: 'Copper', artist: 'June Okafor', rating: 3 },
];
const hashOf = (link) => new URL(link.url).hash;

test('a wall comes back from its link as it was', () => {
  const back = readLink(hashOf(writeLink(BASE, albums, { name: 'Zoë & Łukasz', stars: true, queue: true, country: 'it' })));
  assert.deepEqual(back, {
    ids: [1440857000, 7, 1440857002], ratings: [5, 0, 3], name: 'Zoë & Łukasz', queue: true, country: 'it',
  });
});

test('nothing but the album numbers is in the link unless asked for', () => {
  const { url } = writeLink(BASE, albums);
  assert.equal(url, `${BASE}#wall=ntukdk-7-ntukdm&from=us`);
  assert.equal(new URL(url).search, ''); // everything is after the #, which is not sent to the website
  assert.deepEqual(readLink(hashOf({ url })).ratings, [0, 0, 0]);
});

test('sharing again from an address that already holds a wall replaces it', () => {
  assert.equal(writeLink(`${BASE}#wall=1`, albums.slice(1, 2)).url, `${BASE}#wall=7&from=us`);
});

test('albums without a catalogue number, or past the limit, are left out and counted', () => {
  const many = Array.from({ length: MAX_ALBUMS + 5 }, (_, i) => ({ itunesId: 1440000000 + i, title: 'T' }));
  const link = writeLink(BASE, [{ itunesId: null, title: 'By hand' }, ...many], { stars: true });
  assert.equal(link.shared.length, MAX_ALBUMS);
  assert.equal(link.left, 6);
  assert.ok(link.url.length < 2000);
  assert.equal(readLink(hashOf(link)).ids.length, MAX_ALBUMS);
});

test('an address without a wall is not a wall; a damaged one is empty', () => {
  assert.equal(readLink(''), null);
  assert.equal(readLink('#settings'), null);
  assert.deepEqual(readLink('#wall=').ids, []);
  assert.deepEqual(readLink('#wall=<script>-%00-0--zzzzzzzzzzzz').ids, []);
});

test('a hand-written address cannot bring in anything odd', () => {
  const back = readLink(`#wall=7-x!-7-8&stars=9a47&from=../../x&list=other&name=${encodeURIComponent('\u202Eevil\u0000\n  name '.padEnd(200, 'x'))}`);
  assert.deepEqual(back.ids, [7, 8]);
  assert.deepEqual(back.ratings, [0, 0]);
  assert.equal(back.country, 'us');
  assert.equal(back.queue, false);
  assert.ok(back.name.startsWith('evil name x') && [...back.name].length <= 40);
});

test('stars stay with their album when an entry before it is dropped', () => {
  assert.deepEqual(readLink('#wall=7-!-8&stars=125').ratings, [1, 5]);
});

test('a name keeps its emoji whole', () => {
  assert.equal(cleanName('🎧'.repeat(50)), '🎧'.repeat(40));
});

test('titles and the description of the picture', () => {
  assert.equal(wallTitle('Ada', false), 'Ada’s wall');
  assert.equal(wallTitle('', false), 'A wall of albums');
  assert.equal(wallTitle('Ada', true), 'Ada wants to listen to');
  assert.equal(describePicture({ name: 'Ada', albums, centre: albums[1] }),
    'Ada’s wall: 3 album covers. In the centre, Paper Trams by The Night Porters. Around it: Salt Hours by Marea Lunga and Copper by June Okafor.');
  assert.equal(describePicture({ name: '', albums: albums.slice(0, 1), centre: albums[0] }),
    'A wall of albums: 1 album cover. In the centre, Salt Hours by Marea Lunga.');
});
