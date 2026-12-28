// Opens the app in a real browser with Apple's catalogue and Wikipedia replaced by canned answers, so the
// checks need no network and show only invented albums.

import { createServer } from 'node:http';
import { readFile } from 'node:fs/promises';
import { createRequire } from 'node:module';
import { extname, join, normalize } from 'node:path';
import { fileURLToPath } from 'node:url';

const require = createRequire(import.meta.url);
export const { chromium } = require('playwright');
export const axePath = require.resolve('axe-core/axe.min.js');

const ROOT = fileURLToPath(new URL('../../', import.meta.url));
const TYPES = {
  '.html': 'text/html', '.js': 'text/javascript', '.css': 'text/css', '.png': 'image/png',
  '.svg': 'image/svg+xml', '.webmanifest': 'application/manifest+json',
};

export async function serve() {
  const server = createServer(async (req, res) => {
    const path = normalize(decodeURIComponent(new URL(req.url, 'http://x').pathname));
    const file = join(ROOT, path.endsWith('/') ? `${path}index.html` : path);
    try {
      const body = await readFile(file);
      res.writeHead(200, { 'content-type': TYPES[extname(file)] || 'application/octet-stream' }).end(body);
    } catch {
      res.writeHead(404).end();
    }
  });
  await new Promise((ok) => server.listen(0, '127.0.0.1', ok));
  return { url: `http://127.0.0.1:${server.address().port}/`, close: () => server.close() };
}

// ---------- Invented records ----------

const RECORDS = [
  ['Salt Hours', 'Marea Lunga', 2019, 'Ambient'], ['Paper Trams', 'The Night Porters', 2004, 'Indie'],
  ['Low Orange Sun', 'Ada Verne', 1977, 'Soul'], ['Concrete Garden', 'Hollow Kite', 2012, 'Electronic'],
  ['Seven Small Rivers', 'Imre Solano Quartet', 1961, 'Jazz'], ['Glass Weather', 'Nord Aveny', 1998, 'Pop'],
  ['Postcards from Nowhere in Particular', 'Lena Quist & The Long Way Home', 2021, 'Folk'], ['Radio Tundra', 'Radio Tundra', 1983, 'New Wave'],
  ['Copper', 'June Okafor', 2016, 'R&B'], ['Half a Moon', 'Teatro Minimo', 1972, 'Progressive'],
  ['Slow Engines', 'Veld', 2008, 'Post-Rock'], ['Velvet Arithmetic', 'Sum of Parts', 2023, 'Electronic'],
  ['Atlas of Kitchens', 'Bruna Mota', 1968, 'Bossa Nova'], ['North Pier', 'Eleven Gulls', 1994, 'Shoegaze'],
  ['The Good Umbrella', 'Marlow & Finch', 1970, 'Folk'], ['Bright Machinery', 'Kaito Rei', 1981, 'Synth-Pop'],
  ['Red Thread', 'Sofia Amaral', 2014, 'Classical'], ['Minor Holidays', 'Coast Road', 2001, 'Indie'],
  ['Zero Gravity Tea Room', 'Orbital Aunties', 1999, 'Electronic'], ['Ferns', 'Ferns', 2018, 'Ambient'],
  ['Sunday Voltage', 'The Capacitors', 1979, 'Punk'], ['Dust & Honey', 'Clementine Rhodes', 1965, 'Country'],
  ['Quarter to Blue', 'Imre Solano Quartet', 1959, 'Jazz'], ['Tall Grass Choir', 'Ode Lind', 2010, 'Choral'],
];

const PALETTES = [
  ['#0f3d4c', '#e8b04b', '#f3ead7'], ['#d9482b', '#1c1b29', '#f6d9b8'], ['#f28c28', '#5b1a2e', '#ffe2b0'],
  ['#1f5f4a', '#c9e265', '#0c1f1a'], ['#2440c8', '#f5f0e6', '#f2b41b'], ['#a9d3e6', '#1b3a57', '#f7fbfd'],
  ['#c98b6b', '#2f2a26', '#efe3d3'], ['#5b2a86', '#ff5d73', '#ffd166'],
];

// One of six simple drawings per record, so that every cover on a test wall is different.
export function coverSvg(i) {
  const [a, b, c] = PALETTES[(i * 5 + (i >> 3)) % PALETTES.length];
  const kinds = [
    `<circle cx="300" cy="320" r="170" fill="${b}"/><rect y="320" width="600" height="280" fill="${c}"/><path d="M0 400h600M0 460h600M0 530h600" stroke="${a}" stroke-width="10"/>`,
    Array.from({ length: 7 }, (_, k) => `<rect x="${40 + k * 76}" y="${90 + ((k * 137 + i * 31) % 260)}" width="52" height="600" fill="${k % 2 ? b : c}"/>`).join(''),
    Array.from({ length: 6 }, (_, k) => `<circle cx="300" cy="300" r="${270 - k * 44}" fill="${[b, c, a][k % 3]}"/>`).join(''),
    `<path d="M0 600L220 170L380 420L470 280L600 600Z" fill="${b}"/><circle cx="450" cy="140" r="62" fill="${c}"/>`,
    Array.from({ length: 16 }, (_, k) => `<rect x="${(k % 4) * 150}" y="${Math.floor(k / 4) * 150}" width="150" height="150" rx="${(k * 7 + i) % 3 ? 0 : 75}" fill="${[a, b, c][(k * 5 + i) % 3]}"/>`).join(''),
    `<path d="M-20 ${180 + (i % 5) * 20}C150 60 300 420 620 200V620H-20Z" fill="${b}"/><path d="M-20 420C180 300 360 600 620 400V620H-20Z" fill="${c}"/>`,
  ];
  return `<svg xmlns="http://www.w3.org/2000/svg" width="600" height="600" viewBox="0 0 600 600"><rect width="600" height="600" fill="${a}"/>${kinds[i % 6]}</svg>`;
}

const SONGS = ['Opening Hours', 'The Long Corridor', 'Second Window', 'Blue Kettle', 'Interlude', 'Everyone You Know', 'Lanterns', 'Home by Six'];
export const ID0 = 1440857000;
export const RECORD_COUNT = RECORDS.length;
const art = (i) => `https://is1-ssl.mzstatic.com/image/thumb/test/${i}.jpg/100x100bb.jpg`;

function collection(i) {
  const [collectionName, artistName, year, primaryGenreName] = RECORDS[i];
  return {
    wrapperType: 'collection', collectionType: 'Album', collectionId: ID0 + i, collectionName, artistName, primaryGenreName,
    releaseDate: `${year}-03-01T08:00:00Z`, trackCount: SONGS.length, artworkUrl100: art(i),
    collectionViewUrl: `https://music.apple.com/us/album/${ID0 + i}?uo=4`, copyright: `℗ ${year} Invented Records`,
  };
}

const songsOf = (i) => SONGS.map((trackName, k) => ({
  wrapperType: 'track', kind: 'song', collectionId: ID0 + i, collectionName: RECORDS[i][0], artistName: RECORDS[i][1],
  trackName, trackNumber: k + 1, discNumber: 1, trackTimeMillis: 171000 + k * 23000, trackCount: SONGS.length,
  releaseDate: `${RECORDS[i][2]}-03-01T08:00:00Z`, artworkUrl100: art(i), previewUrl: `https://audio-ssl.itunes.apple.com/${i}-${k}.m4a`,
}));

const known = (id) => id >= ID0 && id < ID0 + RECORDS.length;

export function itunes(url) {
  const q = url.searchParams;
  if (url.pathname === '/lookup') {
    const ids = q.get('id').split(',').map(Number).filter(known);
    return ids.flatMap((id) => [collection(id - ID0), ...(q.get('entity') === 'song' ? songsOf(id - ID0) : [])]);
  }
  const term = q.get('term').toLowerCase();
  const hits = RECORDS.map((r, i) => i).filter((i) => `${RECORDS[i][0]} ${RECORDS[i][1]}`.toLowerCase().includes(term));
  if (q.get('entity') === 'song') return hits.flatMap(songsOf);
  return q.get('entity') === 'album' ? hits.map(collection) : [];
}

// An album as the app stores it.
export function album(i, extra = {}) {
  const c = collection(i);
  return {
    id: `itunes:${c.collectionId}`, itunesId: c.collectionId, title: c.collectionName, artist: c.artistName,
    year: RECORDS[i][2], genre: c.primaryGenreName, trackCount: SONGS.length, durationMs: 2012000,
    tracks: songsOf(i).map((t) => ({ n: t.trackNumber, disc: 1, title: t.trackName, ms: t.trackTimeMillis, preview: t.previewUrl })),
    artwork: art(i).replace('100x100bb', '600x600bb'), appleMusicUrl: c.collectionViewUrl.replace('?uo=4', ''), label: 'Invented Records',
    shelf: 'wall', addedAt: new Date(Date.UTC(2026, 10, 30 - i)).toISOString(), rating: (i * 3) % 6, note: '',
    listenedOn: '2026-11-02', blurb: null, blurbTried: true, colors: null, ...extra,
  };
}

export const backup = (library) => ({
  name: 'wall.json', mimeType: 'application/json',
  buffer: Buffer.from(JSON.stringify({ app: 'spinwall', version: 1, library, history: {} })),
});

// ---------- Pages ----------

// `net` can be changed by a check: { itunes: false } makes the catalogue unreachable.
export async function openApp(browser, url, options = {}) {
  const context = await browser.newContext({
    viewport: { width: 1280, height: 900 }, locale: 'en-US', reducedMotion: 'reduce', serviceWorkers: 'block', ...options,
  });
  const net = { itunes: true, requests: [] };
  const cors = { 'access-control-allow-origin': '*' };
  await context.route((u) => u.origin !== new URL(url).origin, (route) => {
    const u = new URL(route.request().url());
    if (u.hostname.endsWith('.mzstatic.com')) {
      return route.fulfill({ contentType: 'image/svg+xml', headers: cors, body: coverSvg(Number(u.pathname.match(/test\/(\d+)/)[1])) });
    }
    if (u.hostname === 'itunes.apple.com' && net.itunes) {
      net.requests.push(u);
      return route.fulfill({ json: { results: itunes(u) }, headers: cors });
    }
    return route.abort();
  });
  const page = await context.newPage();
  const errors = [];
  page.on('pageerror', (e) => errors.push(String(e)));
  return { context, page, errors, net };
}

export async function restore(page, library) {
  page.once('dialog', (d) => d.accept());
  await page.setInputFiles('#import-file', backup(library));
  await page.waitForFunction((n) => document.querySelectorAll('.cover').length === n, library.filter((a) => a.shelf === 'wall').length);
}
