// Reads a backup file into a wall the app can always draw. The file may be
// hand-edited, cut short or written by another version, so nothing is copied
// as is: each field is checked, and an album without a title is left out.

const text = (v, max = 500) => (typeof v === 'string' ? v.slice(0, max) : '');
const count = (v) => (Number.isFinite(v) && v >= 0 ? v : 0);
const object = (v) => (v && typeof v === 'object' && !Array.isArray(v) ? v : {});

// Only https links are kept, in the form the browser itself would write.
export function httpsUrl(value) {
  try {
    const url = new URL(value);
    return url.protocol === 'https:' ? url.href : '';
  } catch { return ''; }
}

function readTrack(raw, i) {
  const t = object(raw);
  const track = { n: count(t.n) || i + 1, disc: count(t.disc) || 1, title: text(t.title), ms: count(t.ms) };
  // No `preview` field means "never looked up", which the app does later.
  if ('preview' in t) track.preview = httpsUrl(t.preview) || null;
  return track;
}

function readColors(raw) {
  const ok = Array.isArray(raw) && raw.length === 3
    && raw.every((c) => Array.isArray(c) && c.length === 3 && c.every((v) => Number.isFinite(v)));
  return ok ? raw : null;
}

function readAlbum(raw, now) {
  const a = object(raw);
  const title = text(a.title).trim();
  const id = text(a.id) || (Number.isInteger(a.itunesId) ? `itunes:${a.itunesId}` : '');
  if (!title || !id) return null;
  const blurb = object(a.blurb);
  const blurbUrl = httpsUrl(blurb.url);
  return {
    id,
    itunesId: Number.isInteger(a.itunesId) ? a.itunesId : null,
    title,
    artist: text(a.artist),
    year: Number.isInteger(a.year) ? a.year : null,
    genre: text(a.genre),
    trackCount: count(a.trackCount) || (Array.isArray(a.tracks) ? a.tracks.length : 0),
    durationMs: count(a.durationMs),
    tracks: Array.isArray(a.tracks) ? a.tracks.map(readTrack) : [],
    artwork: httpsUrl(a.artwork),
    appleMusicUrl: httpsUrl(a.appleMusicUrl),
    label: text(a.label),
    shelf: a.shelf === 'queue' ? 'queue' : 'wall',
    addedAt: Number.isFinite(Date.parse(text(a.addedAt))) ? a.addedAt : now,
    rating: Math.min(5, Math.round(count(a.rating))),
    note: text(a.note, 20000),
    listenedOn: /^\d{4}-\d{2}-\d{2}$/.test(a.listenedOn) ? a.listenedOn : '',
    blurb: text(blurb.text, 5000) && blurbUrl ? { text: text(blurb.text, 5000), url: blurbUrl } : null,
    blurbTried: a.blurbTried === true,
    colors: readColors(a.colors),
  };
}

function readTracks(raw) {
  const out = {};
  for (const [key, value] of Object.entries(object(raw))) {
    const e = object(value);
    if (key === '__proto__' || !text(e.ar) || !text(e.t) || !count(e.c) || !count(e.l)) continue;
    out[key] = { ar: text(e.ar), t: text(e.t), al: text(e.al) || null, c: e.c, f: count(e.f) || e.l, l: e.l };
    // The minutes of each play, by which a second import recognises them.
    if (Array.isArray(e.m)) out[key].m = e.m.filter(Number.isInteger);
  }
  return out;
}

function readHistory(raw) {
  const h = object(raw);
  const sp = object(h.spotify);
  const lf = object(h.lastfm);
  const resolved = {};
  for (const [key, value] of Object.entries(object(h.resolved))) {
    if (key === '__proto__') continue;
    if (value === false) resolved[key] = false;
    else if (text(value?.album) && text(value?.artist)) resolved[key] = { album: text(value.album), artist: text(value.artist) };
  }
  return {
    spotify: {
      tracks: readTracks(sp.tracks),
      files: Array.isArray(sp.files) ? sp.files.filter((f) => typeof f === 'string') : [],
      plays: count(sp.plays), first: count(sp.first), last: count(sp.last),
    },
    lastfm: {
      tracks: readTracks(lf.tracks), user: text(lf.user, 100),
      plays: count(lf.plays), last: count(lf.last), syncedAt: count(lf.syncedAt),
    },
    resolved,
  };
}

// → { library, history, skipped }, or null when the file isn't a Spinwall backup.
export function readBackup(json, now = new Date().toISOString()) {
  let data;
  try { data = JSON.parse(json); } catch { return null; }
  if (data?.app !== 'spinwall' || !Array.isArray(data.library)) return null;
  const seen = new Set();
  const library = [];
  for (const raw of data.library) {
    const album = readAlbum(raw, now);
    if (!album || seen.has(album.id)) continue;
    seen.add(album.id);
    library.push(album);
  }
  return { library, history: readHistory(data.history), skipped: data.library.length - library.length };
}
