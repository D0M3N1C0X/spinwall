// Offline checks for js/sources.js: text matching, labels, Spotify history,
// and search ranking with Apple's catalogue replaced by captured-style answers.
// Run with: node --test tests/

import { test } from 'node:test';
import assert from 'node:assert/strict';
import {
  norm, trackKey, labelFrom, parseSpotify, aggregate, spotifyUrl, smartSearch, lookupAlbum, lookupAlbums,
  clock, addNewPlays, repairKeys, wasMixedUp,
} from '../js/sources.js';

// Answers keyed by the `entity` parameter of the iTunes URL.
function fakeCatalogue(byEntity) {
  globalThis.fetch = async (url) => {
    const entity = new URL(url).searchParams.get('entity');
    const body = byEntity[entity];
    if (!body) return { ok: false, status: 404, json: async () => ({}) };
    return { ok: true, status: 200, json: async () => body };
  };
}

test('norm folds titles so variants match', () => {
  assert.equal(norm('OK Computer (Remastered)'), 'ok computer');
  assert.equal(norm('Get Lucky (feat. Pharrell Williams and Nile Rodgers)'), 'get lucky');
  assert.equal(norm('The Beatles'), 'beatles');
  assert.equal(norm('Beyoncé & Jay-Z'), 'beyonce and jay z');
  assert.equal(norm('Heroes - 2017 Remaster'), 'heroes');
  assert.equal(norm(), '');
  assert.equal(trackKey('Radiohead', 'Karma Police'), 'radiohead|karma police');
});

test('names in other alphabets, or made of signs, stay apart', () => {
  assert.equal(norm('Кино'), 'кино');
  assert.equal(norm('ガラス (Remastered)'), 'ガラス');
  assert.equal(norm('हिन्दी'), 'हिन्दी');
  assert.equal(norm('÷'), '÷');
  assert.equal(norm('(Interlude)'), '(interlude)');
  const map = aggregate([{ ts: 1, artist: '宇多田ヒカル', track: '光' }, { ts: 2, artist: '米津玄師', track: '感電' }]);
  assert.equal(Object.keys(map).length, 2);
});

test('clock rounds to the second before splitting off the minutes', () => {
  assert.deepEqual([239700, 239400, 61000, 0].map(clock), ['4:00', '3:59', '1:01', '']);
});

test('the same plays from a second kind of file, or a newer export, count once', () => {
  const extended = parseSpotify([
    { ts: '2026-10-01T10:00:42Z', ms_played: 200000, master_metadata_track_name: 'Airbag',
      master_metadata_album_artist_name: 'Radiohead', master_metadata_album_album_name: 'OK Computer' }]);
  const account = parseSpotify([
    { endTime: '2026-10-01 10:00', artistName: 'Radiohead', trackName: 'Airbag', msPlayed: 200000 },
    { endTime: '2026-10-05 09:00', artistName: 'Radiohead', trackName: 'Airbag', msPlayed: 200000 }]);
  const tracks = {};
  assert.equal(addNewPlays(extended, tracks).length, 1);
  assert.equal(addNewPlays(account, tracks).length, 1);
  assert.equal(addNewPlays(extended, tracks).length, 0);
  const e = tracks['radiohead|airbag'];
  assert.deepEqual([e.c, e.m.length, e.al], [2, 2, 'OK Computer']);
});

test('stored plays move to the new keys, and the mixed-up ones are left out', () => {
  const { tracks, dropped } = repairKeys({
    '|': { ar: '宇多田ヒカル', t: '光', al: null, c: 9, f: 1, l: 5 },
    'radiohead|airbag': { ar: 'Radiohead', t: 'Airbag', al: 'OK Computer', c: 2, f: 1, l: 5 },
    'mo|kamikaze': { ar: 'Mø', t: 'Kamikaze', al: null, c: 1, f: 3, l: 3 },
  });
  assert.equal(dropped, 9);
  assert.deepEqual(Object.keys(tracks), ['radiohead|airbag', 'mø|kamikaze']);
  assert.deepEqual(repairKeys(tracks), { tracks, dropped: 0 });
  assert.equal(wasMixedUp({ artist: 'Björk', track: 'Jóga' }), false);
  assert.equal(wasMixedUp({ artist: 'Кино', track: 'Lemon' }), true);
});

test('lookupAlbum asks for every track, not the first fifty', async () => {
  let asked = '';
  globalThis.fetch = async (url) => { asked = url; return { ok: true, json: async () => ({ results: [{ wrapperType: 'collection', collectionId: 1, collectionName: 'X' }] }) }; };
  await lookupAlbum(1);
  assert.equal(new URL(asked).searchParams.get('limit'), '200');
});

test('labelFrom reads the label out of the copyright line', () => {
  const cases = [
    ['℗ 1997 XL Recordings Ltd', 'XL Recordings Ltd'],
    ['℗ 2013 Daft Life Limited under exclusive license to Columbia Records', 'Columbia Records'],
    ['(P) 1959 Columbia Records', 'Columbia Records'],
    ['℗ 2006 Universal Island Records Ltd. A Universal Music Company.', 'Universal Island Records Ltd'],
    ['This Compilation ℗ 2011 Sony Music', 'Sony Music'],
    ['Sub Pop Records', 'Sub Pop Records'],
  ];
  for (const [input, expected] of cases) assert.equal(labelFrom(input), expected, input);
});

test('parseSpotify reads the extended history and skips short plays', () => {
  const plays = parseSpotify([
    { ts: '2026-10-01T10:00:00Z', ms_played: 200000, master_metadata_track_name: 'Airbag',
      master_metadata_album_artist_name: 'Radiohead', master_metadata_album_album_name: 'OK Computer' },
    { ts: '2026-10-01T10:05:00Z', ms_played: 5000, master_metadata_track_name: 'Skipped',
      master_metadata_album_artist_name: 'Radiohead', master_metadata_album_album_name: 'OK Computer' },
    { ts: '2026-10-01T10:06:00Z', ms_played: 90000, master_metadata_track_name: null },
  ]);
  assert.deepEqual(plays, [
    { ts: Date.parse('2026-10-01T10:00:00Z'), artist: 'Radiohead', track: 'Airbag', album: 'OK Computer' },
  ]);
});

test('parseSpotify reads the account-data history without albums', () => {
  const plays = parseSpotify([{ endTime: '2026-10-02 21:15', artistName: 'Björk', trackName: 'Jóga', msPlayed: 305000 }]);
  assert.deepEqual(plays, [{ ts: Date.parse('2026-10-02T21:15:00Z'), artist: 'Björk', track: 'Jóga', album: null }]);
});

test('parseSpotify says so when the file is not a history', () => {
  assert.throws(() => parseSpotify({ not: 'a list' }), /Spotify history/);
  assert.throws(() => parseSpotify([{ foo: 1 }]), /Streaming_History/);
  assert.deepEqual(parseSpotify([]), []);
});

test('aggregate counts plays and keeps first, last and album', () => {
  const map = aggregate([
    { ts: 300, artist: 'Radiohead', track: 'Airbag', album: null },
    { ts: 100, artist: 'Radiohead', track: 'Airbag (Remastered)', album: 'OK Computer' },
    { ts: 500, artist: 'Radiohead', track: 'Airbag', album: 'OK Computer OKNOTOK' },
    { ts: 400, artist: '', track: 'No artist', album: null },
  ]);
  assert.deepEqual(Object.keys(map), ['radiohead|airbag']);
  assert.deepEqual(map['radiohead|airbag'], { ar: 'Radiohead', t: 'Airbag', al: 'OK Computer OKNOTOK', c: 3, f: 100, l: 500 });
});

test('spotifyUrl builds a search link', () => {
  assert.equal(spotifyUrl({ artist: 'Daft Punk', title: 'Random Access Memories' }),
    'https://open.spotify.com/search/Daft%20Punk%20Random%20Access%20Memories');
});

test('smartSearch puts the full album first, singles last', async () => {
  const song = (collectionId, collectionName) => ({
    collectionId, collectionName, artistName: 'Daft Punk', releaseDate: '2013-05-17T07:00:00Z',
    trackCount: 13, artworkUrl100: 'https://is1.mzstatic.com/a/100x100bb.jpg',
  });
  fakeCatalogue({
    song: { results: [song(2, 'Get Lucky - Single'), song(2, 'Get Lucky - Single'), song(1, 'Random Access Memories'), { trackName: 'no album' }] },
    album: { results: [
      { wrapperType: 'collection', collectionId: 3, collectionName: 'Random Access Memories (10th Anniversary Edition)', artistName: 'Daft Punk', releaseDate: '2023-05-12T07:00:00Z', trackCount: 22 },
      { wrapperType: 'collection', collectionId: 1, collectionName: 'Random Access Memories', artistName: 'Daft Punk', releaseDate: '2013-05-17T07:00:00Z', trackCount: 13 },
    ] },
  });
  const results = await smartSearch('Daft Punk Random Access Memories');
  assert.deepEqual(results.map((r) => r.itunesId), [1, 3, 2]);
  assert.equal(results[0].thumb, 'https://is1.mzstatic.com/a/120x120bb.jpg');
  assert.equal(results[0].year, 2013);
});

test('smartSearch still answers when the song search fails', async () => {
  fakeCatalogue({ album: { results: [{ wrapperType: 'collection', collectionId: 9, collectionName: 'Kid A', artistName: 'Radiohead' }] } });
  const results = await smartSearch('Kid A');
  assert.deepEqual(results.map((r) => r.title), ['Kid A']);
});

test('lookupAlbum builds the album with tracks in disc order', async () => {
  fakeCatalogue({ song: { results: [
    { wrapperType: 'collection', collectionId: 7, collectionName: 'Blonde', artistName: 'Frank Ocean', releaseDate: '2016-08-20T07:00:00Z',
      primaryGenreName: 'R&B/Soul', artworkUrl100: 'https://x/100x100bb.jpg', collectionViewUrl: 'https://music.apple.com/album/7?uo=4',
      copyright: '℗ 2016 Boys Don’t Cry' },
    { wrapperType: 'track', kind: 'song', discNumber: 1, trackNumber: 2, trackName: 'Ivy', trackTimeMillis: 249000 },
    { wrapperType: 'track', kind: 'song', discNumber: 1, trackNumber: 1, trackName: 'Nikes', trackTimeMillis: 314000, previewUrl: 'https://p/1.m4a' },
    { wrapperType: 'track', kind: 'music-video', discNumber: 1, trackNumber: 3, trackName: 'Video' },
  ] } });
  const album = await lookupAlbum(7);
  assert.equal(album.id, 'itunes:7');
  assert.deepEqual(album.tracks.map((t) => t.title), ['Nikes', 'Ivy']);
  assert.equal(album.tracks[0].preview, 'https://p/1.m4a');
  assert.equal(album.tracks[1].preview, null);
  assert.equal(album.durationMs, 563000);
  assert.equal(album.trackCount, 2);
  assert.equal(album.artwork, 'https://x/600x600bb.jpg');
  assert.equal(album.appleMusicUrl, 'https://music.apple.com/album/7');
  assert.equal(album.label, 'Boys Don’t Cry');
});

test('lookupAlbum reports a missing album instead of returning nothing', async () => {
  fakeCatalogue({ song: { results: [] } });
  await assert.rejects(lookupAlbum(1), /Album not found/);
});

test('lookupAlbums asks once for many, keeps their order, and looks here for what is missing there', async () => {
  const collection = (id) => ({ wrapperType: 'collection', collectionId: id, collectionName: `Album ${id}`, artistName: 'A', artworkUrl100: 'https://x/1/100x100bb.jpg' });
  const asked = [];
  globalThis.fetch = async (url) => {
    const q = new URL(url).searchParams;
    const ids = q.get('id').split(',').map(Number);
    asked.push([q.get('country'), ids.length]);
    const has = q.get('country') === 'xx' ? (id) => id > 3 : (id) => id !== 1;
    return { ok: true, json: async () => ({ results: ids.filter(has).map(collection).reverse() }) };
  };
  const ids = Array.from({ length: 150 }, (_, i) => i + 1);
  const found = await lookupAlbums(ids, 'xx');
  assert.deepEqual(asked.map(([, n]) => n), [100, 50, 3]);
  assert.deepEqual(found.map((a) => a.itunesId), ids.slice(1));
  assert.equal(found[0].tracks, null);
  assert.equal(found[0].artwork, 'https://x/1/600x600bb.jpg');
});
