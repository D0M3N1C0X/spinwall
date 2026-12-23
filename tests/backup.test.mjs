// Offline checks for js/backup.js: what a restored file may and may not bring in.

import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readBackup, httpsUrl } from '../js/backup.js';

const NOW = '2026-01-02T03:04:05.000Z';
const album = {
  id: 'itunes:1', itunesId: 1, title: 'OK Computer', artist: 'Radiohead', year: 1997, genre: 'Alternative',
  trackCount: 1, durationMs: 1000, tracks: [{ n: 1, disc: 1, title: 'Airbag', ms: 1000, preview: 'https://a.example/x.m4a' }],
  artwork: 'https://is1-ssl.mzstatic.com/a/600x600bb.jpg', appleMusicUrl: 'https://music.apple.com/album/1', label: 'XL',
  shelf: 'wall', addedAt: '2025-05-01T10:00:00.000Z', rating: 5, note: 'Loud.', listenedOn: '2025-05-01',
  blurb: { text: 'An album.', url: 'https://en.wikipedia.org/wiki/OK_Computer' }, blurbTried: false,
  colors: [[1, 2, 3], [4, 5, 6], [7, 8, 9]],
};
const history = {
  spotify: { tracks: { 'radiohead|airbag': { ar: 'Radiohead', t: 'Airbag', al: 'OK Computer', c: 3, f: 10, l: 20, m: [0, 1] } }, files: ['a.json|9'], plays: 3, first: 10, last: 20 },
  lastfm: { tracks: {}, user: 'someone', plays: 0, last: 0, syncedAt: 0 },
  resolved: { 'a|b': { album: 'B', artist: 'A' }, 'c|d': false },
};
const file = (library, extra = {}) => JSON.stringify({ app: 'spinwall', version: 1, library, ...extra });

test('a backup the app saved comes back unchanged', () => {
  const back = readBackup(file([album], { history }), NOW);
  assert.deepEqual(back, { library: [album], history, skipped: 0 });
});

test('a file that is not a backup is refused', () => {
  for (const bad of ['', '{', 'null', '[]', '{"app":"other","library":[]}', '{"app":"spinwall"}']) {
    assert.equal(readBackup(bad), null);
  }
});

test('albums that could not be drawn are left out and counted', () => {
  const back = readBackup(file([null, 7, {}, { id: 'x' }, { title: 'No id' }, album, album]), NOW);
  assert.deepEqual(back.library.map((a) => a.id), ['itunes:1']);
  assert.equal(back.skipped, 6);
});

test('an album with only a title and an id gets safe defaults', () => {
  const [a] = readBackup(file([{ id: 'x', title: 'T', addedAt: 'soon', rating: 99, colors: 'red', tracks: [null] }]), NOW).library;
  assert.equal(a.addedAt, NOW);
  assert.equal(a.artist, '');
  assert.equal(a.rating, 5);
  assert.equal(a.colors, null);
  assert.deepEqual(a.tracks, [{ n: 1, disc: 1, title: '', ms: 0 }]); // no preview field: looked up later
});

test('only https links survive', () => {
  assert.equal(httpsUrl('javascript:alert(1)'), '');
  assert.equal(httpsUrl('http://a.example/'), '');
  assert.equal(httpsUrl('https://a.example/x")'), 'https://a.example/x%22)');
  const [a] = readBackup(file([{ ...album, appleMusicUrl: 'javascript:1', artwork: 'data:x', blurb: { text: 'T', url: 'javascript:1' } }])).library;
  assert.deepEqual([a.appleMusicUrl, a.artwork, a.blurb], ['', '', null]);
});

test('a damaged history becomes an empty one', () => {
  const h = readBackup(file([], { history: { spotify: null, lastfm: 'x', resolved: [1] } })).history;
  assert.deepEqual(h.spotify, { tracks: {}, files: [], plays: 0, first: 0, last: 0 });
  assert.deepEqual(h.resolved, {});
  assert.deepEqual(readBackup(file([], { history: { spotify: { tracks: { k: { ar: 'A' } } } } })).history.spotify.tracks, {});
});
