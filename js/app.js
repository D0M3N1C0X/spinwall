import * as store from './store.js';
import * as src from './sources.js';
import { CoverFlow } from './coverflow.js';
import { PreviewPlayer } from './preview.js';
import { readBackup } from './backup.js';
import { cleanName, describePicture, readLink, wallTitle, writeLink } from './share.js';
import { drawWall, toPng } from './picture.js';

const $ = (sel) => document.querySelector(sel);
const esc = (s) => String(s ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));

const emptyHistory = () => ({
  spotify: { tracks: {}, files: [], plays: 0, first: 0, last: 0 },
  lastfm: { tracks: {}, user: '', plays: 0, last: 0, syncedAt: 0 },
  resolved: {}, // trackKey → { album, artist } for Spotify files without album names
});

const state = {
  library: [],
  history: emptyHistory(),
  sort: store.pref('sort') || 'added',
  shelf: store.pref('shelf') === 'queue' ? 'queue' : 'wall', // "My wall" or "To listen"
  current: null,
  visit: null, // someone else's wall, opened from a link: { name, queue, country, albums }. Never saved.
};

const shelfOf = (album) => album.shelf || 'wall';
const onShelf = (shelf) => state.library.filter((a) => shelfOf(a) === shelf);

// ---------- Formatting ----------

const dateFmt = new Intl.DateTimeFormat('en', { day: 'numeric', month: 'short', year: 'numeric' });
const fmtDate = (ms) => dateFmt.format(new Date(ms));
const plural = (n, word) => `${n.toLocaleString('en')} ${word}${n === 1 ? '' : 's'}`;
const songs = (a) => (a.trackCount ? plural(a.trackCount, 'song') : '');
function minutes(a) {
  const m = Math.round((a.durationMs || 0) / 60000);
  if (!m) return '';
  if (m < 60) return `${m} min`;
  return m % 60 ? `${Math.floor(m / 60)} hr ${m % 60} min` : `${m / 60} hr`;
}
function isoDate(ms) {
  const d = new Date(ms);
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`;
}
function relative(ms) {
  const days = Math.floor((Date.now() - ms) / 86400000);
  if (days <= 0) return 'today';
  if (days === 1) return 'yesterday';
  if (days < 7) return `${days} days ago`;
  return fmtDate(ms);
}

// ---------- Saving ----------

// If the browser refuses to store (private window, no space), say so once: the wall would be gone on reload.
let saveWarned = false;
async function save(key, value) {
  if (await store.set(key, value) || saveWarned) return;
  saveWarned = true;
  toast('This browser isn’t saving your changes. Save a backup from Settings.');
}

let saveTimer = 0;
function saveLibrary() {
  clearTimeout(saveTimer);
  saveTimer = setTimeout(() => { saveTimer = 0; save('library', state.library); }, 250);
}
const saveHistory = () => save('history', state.history);

// Closing the app or switching away saves at once instead of waiting.
document.addEventListener('visibilitychange', () => {
  if (document.visibilityState !== 'hidden' || !saveTimer) return;
  clearTimeout(saveTimer);
  saveTimer = 0;
  save('library', state.library);
});

function update(album, patch) {
  Object.assign(album, patch);
  saveLibrary();
}

// For screen readers. What is outside an open sheet is silent, so each sheet has its own place for messages.
function say(text) {
  const el = document.querySelector('dialog[open] [role="status"]') || $('#said');
  el.textContent = '';
  setTimeout(() => { el.textContent = text; }, 50); // emptied first, so the same message is read twice
}

let toastTimer = 0;
function toast(text) {
  say(text);
  const el = $('#toast');
  el.textContent = text;
  el.hidden = false;
  el.style.animation = 'none';
  void el.offsetWidth;
  el.style.animation = '';
  clearTimeout(toastTimer);
  toastTimer = setTimeout(() => { el.hidden = true; }, 2800);
}

// In a group of tabs or stars only one button is a Tab stop, and the arrow keys move to the next.
function arrowKeys(group, selector, choose) {
  group.addEventListener('keydown', (e) => {
    const step = { ArrowRight: 1, ArrowDown: 1, ArrowLeft: -1, ArrowUp: -1 }[e.key];
    if (!step || !e.target.matches(selector)) return;
    e.preventDefault();
    const all = [...group.querySelectorAll(selector)];
    const next = choose(all, all.indexOf(e.target), step);
    next?.focus();
  });
}
const nextTab = (all, i, step) => {
  const tab = all[(i + step + all.length) % all.length];
  tab.click();
  return tab;
};

// ---------- Listening statistics ----------

const historySources = () => [state.history.spotify.tracks, state.history.lastfm.tracks];
const hasHistory = () => historySources().some((m) => Object.keys(m).length > 0);

// Plays of an album = plays of its songs. Spotify and Last.fm often record the
// same plays, so for each song we take the higher of the two counts, not the sum.
function statsFor(album) {
  let plays = 0;
  let first = Infinity;
  let last = 0;
  let top = null;
  const seen = new Set();
  for (const t of album.tracks || []) {
    const key = src.trackKey(album.artist, t.title);
    if (seen.has(key)) continue;
    seen.add(key);
    let c = 0;
    for (const m of historySources()) {
      const e = m[key];
      if (!e) continue;
      c = Math.max(c, e.c);
      first = Math.min(first, e.f);
      last = Math.max(last, e.l);
    }
    if (!c) continue;
    plays += c;
    if (!top || c > top.c) top = { title: t.title, c, key };
  }
  return plays ? { plays, first, last, top } : null;
}

// ---------- Backdrop colours ----------

function luminance(rgb) {
  const [r, g, b] = rgb.map((v) => {
    const x = v / 255;
    return x <= 0.03928 ? x / 12.92 : ((x + 0.055) / 1.055) ** 2.4;
  });
  return 0.2126 * r + 0.7152 * g + 0.0722 * b;
}

// Darkens a colour until white text on it stays easy to read.
function tone(rgb, maxL) {
  let c = rgb.map((v) => Math.max(0, v));
  for (let k = 0; k < 40 && luminance(c) > maxL; k++) c = c.map((v) => v * 0.9);
  return c.map(Math.round);
}

function extractColors(url) {
  return new Promise((resolve) => {
    const img = new Image();
    img.crossOrigin = 'anonymous';
    img.onload = () => {
      try {
        const N = 24;
        const canvas = document.createElement('canvas');
        canvas.width = canvas.height = N;
        const ctx = canvas.getContext('2d', { willReadFrequently: true });
        ctx.drawImage(img, 0, 0, N, N);
        const d = ctx.getImageData(0, 0, N, N).data;
        const halves = [[0, 0, 0, 0], [0, 0, 0, 0]];
        for (let i = 0; i < d.length; i += 4) {
          const r = d[i], g = d[i + 1], b = d[i + 2];
          const max = Math.max(r, g, b);
          const sat = max ? (max - Math.min(r, g, b)) / max : 0;
          const w = 0.15 + sat * sat * 3; // colourful pixels count more than greys
          const h = halves[Math.floor(i / 4 / N) < N / 2 ? 0 : 1];
          h[0] += r * w; h[1] += g * w; h[2] += b * w; h[3] += w;
        }
        const [top, bottom] = halves.map((h) => h.slice(0, 3).map((v) => v / h[3]));
        resolve([tone(top, 0.15), tone(bottom, 0.08), tone(top.map((v, i) => (v + bottom[i]) / 2), 0.035)]);
      } catch {
        resolve(null);
      }
    };
    img.onerror = () => resolve(null);
    img.src = url;
  });
}

const layers = [...document.querySelectorAll('#backdrop .layer')];
let layerIdx = 0;
function paint(colors, artwork) {
  const prev = layers[layerIdx];
  layerIdx ^= 1;
  const next = layers[layerIdx];
  const [c1, c2, base] = (colors || [[44, 44, 52], [20, 20, 24], [20, 20, 24]]).map((c) => `rgb(${c.join(',')})`);
  const glow = `radial-gradient(120% 75% at 12% 0%, ${c1} 0%, transparent 72%), radial-gradient(110% 80% at 100% 100%, ${c2} 0%, transparent 72%)`;
  // A small copy of the cover is plenty once it's blurred this much.
  const art = artwork ? `url("${artwork.replace(/\/\d+x\d+bb\.jpg$/, '/200x200bb.jpg')}"), ` : '';
  next.style.background = `${art}${glow}, ${base}`;
  next.style.backgroundSize = 'cover';
  next.style.backgroundPosition = 'center';
  next.classList.add('on');
  prev.classList.remove('on');
  document.querySelector('meta[name="theme-color"]').content = base;
}

async function backdropFor(album) {
  if (!album.colors) {
    const colors = await extractColors(album.artwork);
    if (!colors) return;
    update(album, { colors });
  }
  if (state.current === album) paint(album.colors, album.artwork);
}

// ---------- Wall ----------

const flow = new CoverFlow($('#stage'), { onCenter, onFlip, renderBack });

function sorted() {
  if (state.visit) return [...state.visit.albums]; // in the order they chose
  const byName = (a, b) => a.artist.localeCompare(b.artist, 'en', { sensitivity: 'base' });
  const orders = {
    added: (a, b) => b.addedAt.localeCompare(a.addedAt),
    artist: (a, b) => byName(a, b) || (a.year ?? 0) - (b.year ?? 0),
    year: (a, b) => (a.year ?? 9999) - (b.year ?? 9999) || byName(a, b),
    rating: (a, b) => (b.rating || 0) - (a.rating || 0) || b.addedAt.localeCompare(a.addedAt),
  };
  const order = state.shelf === 'queue' && state.sort === 'rating' ? 'added' : state.sort;
  return onShelf(state.shelf).sort(orders[order] || orders.added);
}

function refreshWall(centerId = state.current?.id) {
  const queue = state.shelf === 'queue';
  const { visit } = state;
  const empty = (visit ? visit.albums : onShelf(state.shelf)).length === 0;
  const focus = document.activeElement;
  // What is about to be hidden, or rebuilt, can't keep the focus.
  const orphan = $(empty ? '#info' : '#empty').contains(focus) || $('#stage').contains(focus);
  renderShelfSwitch();
  $('#empty h2').textContent = queue ? 'Nothing to listen to yet' : 'Your wall is empty';
  $('#empty p').textContent = queue
    ? 'Keep here the albums you want to discover. When you’ve heard one, it moves to your wall with one tap.'
    : 'Add the albums you’ve listened to, then flip through them like a shelf of records.';
  $('#empty [data-action="add"]').textContent = queue ? 'Find an album to discover' : 'Add your first album';
  $('#empty [data-action="demo"]').hidden = queue;
  $('#empty').hidden = !empty || Boolean(visit);
  $('#visit').hidden = !visit;
  $('#shelf-switch').hidden = Boolean(visit);
  $('#btn-add').hidden = Boolean(visit);
  $('#btn-share').hidden = empty || Boolean(visit);
  $('#wall').hidden = empty;
  $('#wall-bar').hidden = empty;
  $('#info').hidden = empty;
  if (empty) {
    state.current = null;
    player.stop(); // no album left on screen to stop it from
    flow.setItems([], null);
    paint(null);
    if (orphan && !visit) $('#empty [data-action="add"]').focus();
    return;
  }
  $('#hint').hidden = Boolean(store.pref('hintSeen'));
  flow.setItems(sorted(), centerId);
  if (orphan) flow.focus();
}

function renderShelfSwitch() {
  const sw = $('#shelf-switch');
  sw.dataset.tab = state.shelf;
  sw.querySelectorAll('[data-shelf]').forEach((b) => {
    const on = b.dataset.shelf === state.shelf;
    b.setAttribute('aria-selected', String(on));
    b.tabIndex = on ? 0 : -1;
    if (on) $('#shelf').setAttribute('aria-labelledby', b.id);
    const n = onShelf(b.dataset.shelf).length;
    b.querySelector('.count').textContent = n ? String(n) : '';
  });
}

function showShelf(shelf, centerId) {
  state.shelf = store.pref('shelf', shelf);
  state.visit = null;
  player.stop();
  state.current = null;
  refreshWall(centerId ?? store.pref(`center.${shelf}`));
}

$('#shelf-switch').addEventListener('click', (e) => {
  const b = e.target.closest('[data-shelf]');
  if (b && b.dataset.shelf !== state.shelf) showShelf(b.dataset.shelf);
});
arrowKeys($('#shelf-switch'), '[data-shelf]', nextTab);

let centerTimer = 0;
let firstCenter = true;
function onCenter(i) {
  const album = flow.items[i];
  if (!album) return;
  if (!firstCenter && state.current !== album) hideHint();
  firstCenter = false;
  if (player.album && player.album !== album) player.stop();
  state.current = album;
  renderInfo(album);
  $('#position').textContent = `${i + 1} of ${flow.count}`;
  for (const [side, end] of [['prev', i === 0], ['next', i === flow.count - 1]]) {
    const btn = document.querySelector(`.nav-btn.${side}`);
    if (document.activeElement === btn) {
      if (end) flow.focus(); // the button is about to go
      else say(`${album.title} by ${album.artist}, ${i + 1} of ${flow.count}`);
    }
    btn.disabled = end;
  }
  clearTimeout(centerTimer);
  centerTimer = setTimeout(() => {
    backdropFor(album);
    ensureBlurb(album);
    if (!state.visit) store.pref(`center.${state.shelf}`, album.id);
  }, 140);
}

function onFlip(flipped) {
  const btn = $('#i-flip');
  btn.textContent = flipped ? 'Show cover' : 'Show songs';
  if (flipped) hideHint();
}

function hideHint() {
  if ($('#hint').hidden) return;
  $('#hint').hidden = true;
  store.pref('hintSeen', '1');
}

function renderBack(el, album) {
  const stats = statsFor(album);
  const multiDisc = new Set((album.tracks || []).map((t) => t.disc)).size > 1;
  let disc = 0;
  const rows = (album.tracks || []).map((t, i) => {
    let head = '';
    if (multiDisc && t.disc !== disc) {
      disc = t.disc;
      head = `<li class="disc">Disc ${disc}</li>`;
    }
    const isTop = stats?.top?.c > 1 && stats.top.key === src.trackKey(album.artist, t.title);
    const verb = t.preview ? '<span class="vh">Play a 30-second preview of </span>' : '';
    const most = isTop ? '<span class="vh"> (your most played)</span>' : '';
    const inner = `<span class="n" aria-hidden="true"><span class="num">${esc(t.n)}</span>${PLAY_ICON}${EQ}</span><span class="t">${verb}${esc(t.title)}${most}</span><span class="d">${src.clock(t.ms)}</span>`;
    const row = t.preview
      ? `<button class="track-btn" type="button" data-play="${i}">${inner}</button>`
      : `<div class="track-btn no-preview">${inner}</div>`;
    return `${head}<li class="track${isTop ? ' top' : ''}" data-i="${i}">${row}</li>`;
  }).join('');
  el.innerHTML = `
    <button class="back-head" type="button" data-action="unflip">
      <span class="back-titles"><span class="vh">Turn back to the cover of </span><strong>${esc(album.title)}</strong><span>${esc([songs(album), minutes(album)].filter(Boolean).join(' · '))}</span></span>
      <svg viewBox="0 0 24 24" aria-hidden="true"><path d="M4 12a8 8 0 1 0 2.3-5.6M4 4v4h4"/></svg>
    </button>
    <ol class="tracks" aria-label="Songs">${rows || `<li class="no-songs">${album.tracks ? 'No song list available' : songsFailed.has(album) ? 'Couldn’t load the songs. Turn the cover back and try again.' : 'Loading the songs…'}</li>`}</ol>
    <div class="back-actions">
      <a href="${esc(sicuro(album.appleMusicUrl))}" target="_blank" rel="noopener">Apple Music</a>
      <a href="${esc(sicuro(src.spotifyUrl(album)))}" target="_blank" rel="noopener">Spotify</a>
    </div>`;
  paintPlayback(player);
  if (album.tracks) ensurePreviews(album);
  else ensureSongs(album);
}

// Albums of a shared wall arrive without songs, which are asked for when a cover is turned.
const songsLoading = new Set();
const songsFailed = new Set();
async function ensureSongs(album) {
  if (songsLoading.has(album) || songsFailed.has(album)) return;
  songsLoading.add(album);
  try {
    const { tracks, durationMs, trackCount } = await src.lookupAlbum(album.itunesId, album.country);
    Object.assign(album, { tracks, durationMs, trackCount });
    say(plural(tracks.length, 'song'));
  } catch {
    songsFailed.add(album);
    say('Couldn’t load the songs');
  }
  songsLoading.delete(album);
  if (state.current !== album) { songsFailed.delete(album); return; }
  renderInfo(album);
  flow.refreshBack();
  songsFailed.delete(album); // shown once: the next turn tries again
}

// ---------- Previews ----------

const PLAY_ICON = '<svg class="ic-play" viewBox="0 0 24 24" aria-hidden="true"><path d="M8 5.5v13l11-6.5z"/></svg>';
const PAUSE_ICON = '<svg class="ic-pause" viewBox="0 0 24 24" aria-hidden="true"><path d="M7 5h3.5v14H7zM13.5 5H17v14h-3.5z"/></svg>';
const EQ = '<span class="eq" aria-hidden="true"><i></i><i></i><i></i></span>';

const player = new PreviewPlayer(paintPlayback);

function paintPlayback(p) {
  const album = flow.items[flow.center];
  document.querySelectorAll('.cover.center .back .track').forEach((li) => {
    const active = p.album === album && Number(li.dataset.i) === p.index;
    li.classList.toggle('active', active);
    li.classList.toggle('paused', active && !p.playing);
    if (active) li.style.setProperty('--p', `${(p.progress * 100).toFixed(1)}%`);
    const btn = li.querySelector('button');
    if (btn) btn.setAttribute('aria-pressed', String(active && p.playing));
  });
  const pill = $('#now-playing');
  pill.hidden = !p.album;
  if (!p.album) return;
  pill.classList.toggle('paused', !p.playing);
  pill.querySelector('.np-text').textContent = p.track.title;
  pill.querySelector('.np-icon').innerHTML = p.playing ? PAUSE_ICON : PLAY_ICON;
  pill.setAttribute('aria-label', `${p.playing ? 'Pause' : 'Play'} the preview of ${p.track.title}`);
}

// Albums added before previews existed get their clip links once, quietly.
const previewChecks = new Set();
async function ensurePreviews(album) {
  if (!album.tracks?.length || album.tracks.some((t) => 'preview' in t) || previewChecks.has(album.id)) return;
  previewChecks.add(album.id);
  try {
    const fresh = await src.lookupAlbum(album.itunesId);
    const byPos = new Map(fresh.tracks.map((t) => [`${t.disc}-${t.n}`, t.preview]));
    update(album, {
      tracks: album.tracks.map((t) => ({ ...t, preview: byPos.get(`${t.disc}-${t.n}`) || null })),
      label: album.label || fresh.label,
    });
    if (flow.flipped && flow.items[flow.center] === album) flow.refreshBack();
  } catch {
    previewChecks.delete(album.id); // offline: try again next time
  }
}

// Links come from the catalogue or from a backup file someone may have edited: only https links are used.
function sicuro(url) {
  try { return new URL(url).protocol === 'https:' ? url : '#'; } catch { return '#'; }
}

// ---------- Info panel ----------

const STAR = '<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M12 2.6l2.9 6 6.5.8-4.8 4.5 1.2 6.5L12 17.3l-5.8 3.1 1.2-6.5-4.8-4.5 6.5-.8z"/></svg>';
const starsEl = $('#i-stars');
starsEl.innerHTML = [1, 2, 3, 4, 5]
  .map((n) => `<button type="button" role="radio" data-star="${n}" aria-label="${plural(n, 'star')}">${STAR}</button>`).join('');

function renderStars(rating = 0) {
  starsEl.querySelectorAll('button').forEach((b) => {
    const n = Number(b.dataset.star);
    b.classList.toggle('on', n <= rating);
    b.setAttribute('aria-checked', String(n === rating));
    b.tabIndex = n === (rating || 1) ? 0 : -1;
  });
}

function renderInfo(album) {
  $('#i-title').textContent = album.title;
  $('#i-artist').textContent = album.artist;
  $('#i-meta').textContent = [album.year, album.genre, songs(album), minutes(album)].filter(Boolean).join(' · ');
  const { visit } = state;
  const queue = !visit && shelfOf(album) === 'queue';
  $('#info').dataset.shelf = visit ? 'visit' : queue ? 'queue' : 'wall';
  $('#i-visit').hidden = !visit;
  if (visit) renderKeep(album);
  $('#i-queue').hidden = !queue;
  if (queue) $('#i-since').textContent = `On your list since ${fmtDate(Date.parse(album.addedAt))}`;
  $('#i-notes-label').textContent = queue ? 'Why you want to hear it' : 'Your notes';
  $('#i-note').placeholder = queue ? 'Who recommended it? What caught your ear?' : 'What did it make you feel? Where were you?';
  $('#i-remove').textContent = queue ? 'Remove from list' : 'Remove from wall';
  renderStars(album.rating);
  $('#i-date').value = album.listenedOn || '';
  $('#i-note').value = album.note || '';
  renderStats(album);
  renderBlurb(album);
}

function renderStats(album) {
  const el = $('#i-stats');
  const s = statsFor(album);
  // On someone else's wall, only what there is to say.
  $('#i-stats-label').hidden = el.hidden = Boolean(state.visit) && !s;
  if (shelfOf(album) === 'queue') {
    el.innerHTML = s
      ? `<p>You’ve already played its songs <strong>${plural(s.plays, 'time')}</strong>, last ${relative(s.last)}. Time to move it to your wall?</p>`
      : '<p class="muted">You haven’t played it yet.</p>';
    return;
  }
  if (s) {
    el.innerHTML = `
      <p>You’ve played its songs <strong>${plural(s.plays, 'time')}</strong>.</p>
      ${s.top.c > 1 ? `<p>Most played: <strong>${esc(s.top.title)}</strong> (${plural(s.top.c, 'time')})</p>` : ''}
      <p class="muted">First played ${fmtDate(s.first)} · last played ${relative(s.last)}</p>`;
  } else if (hasHistory()) {
    el.innerHTML = '<p class="muted">Not in your listening history yet.</p>';
  } else {
    el.innerHTML = '<p class="muted">Add your Spotify or Last.fm history to see how often you play it. <button class="text-btn" type="button" data-action="settings">Add history</button></p>';
  }
}

const blurbLoading = new Set();
const blurbFailed = new Set();
function renderBlurb(album) {
  const el = $('#i-blurb');
  if (album.blurb) {
    el.innerHTML = `<p>${esc(album.blurb.text)}</p><a class="credit" href="${esc(sicuro(album.blurb.url))}" target="_blank" rel="noopener">Read more on Wikipedia ›</a>`;
  } else if (album.blurbTried) {
    el.innerHTML = '<p class="muted">Wikipedia doesn’t have a page for this album yet.</p>';
  } else if (blurbFailed.has(album.id)) {
    el.innerHTML = '<p class="muted">Couldn’t load the description. Check your internet connection.</p>';
  } else {
    el.innerHTML = '<p class="muted">Looking it up…</p>';
  }
}

async function ensureBlurb(album) {
  if (album.blurb || album.blurbTried || blurbLoading.has(album.id)) return;
  blurbLoading.add(album.id);
  blurbFailed.delete(album.id);
  try {
    const blurb = await src.fetchBlurb(album.title, album.artist);
    update(album, { blurb, blurbTried: true });
  } catch {
    blurbFailed.add(album.id);
  } finally {
    blurbLoading.delete(album.id);
  }
  if (state.current === album) renderBlurb(album);
}

starsEl.addEventListener('click', (e) => {
  const b = e.target.closest('[data-star]');
  const album = state.current;
  if (!b || !album) return;
  const n = Number(b.dataset.star);
  update(album, { rating: album.rating === n ? 0 : n });
  renderStars(album.rating);
  if (!album.rating) say('Rating removed');
});
arrowKeys(starsEl, '[data-star]', (all, i, step) => {
  const album = state.current;
  if (!album) return null;
  const rating = Math.min(5, Math.max(1, (album.rating || 0) + step));
  update(album, { rating });
  renderStars(rating);
  return all[rating - 1];
});
$('#i-date').addEventListener('change', (e) => state.current && update(state.current, { listenedOn: e.target.value }));
$('#i-note').addEventListener('input', (e) => state.current && update(state.current, { note: e.target.value }));
$('#i-flip').addEventListener('click', (e) => {
  flow.toggleFlip();
  if (flow.flipped && e.detail === 0) flow.focus(); // pressed from the keyboard: go to the songs, which come earlier on the page
  $('#wall').scrollIntoView({ block: 'nearest', behavior: matchMedia('(prefers-reduced-motion: reduce)').matches ? 'auto' : 'smooth' });
});
$('#i-remove').addEventListener('click', () => {
  const album = state.current;
  if (!album) return;
  const where = shelfOf(album) === 'queue' ? 'your list' : 'your wall';
  if (!confirm(`Remove “${album.title}” from ${where}? Your notes for it will be deleted.`)) return;
  const at = flow.center;
  state.library = state.library.filter((a) => a !== album);
  saveLibrary();
  const next = sorted();
  state.current = null;
  refreshWall(next[Math.min(at, next.length - 1)]?.id);
  toast(`Removed from ${where}`);
});

// From "To listen" to the wall: today becomes the day you listened to it.
$('#i-listened').addEventListener('click', () => {
  const album = state.current;
  if (!album) return;
  const at = flow.center;
  update(album, { shelf: 'wall', addedAt: new Date().toISOString(), listenedOn: isoDate(Date.now()) });
  const next = sorted();
  state.current = null;
  refreshWall(next[Math.min(at, next.length - 1)]?.id);
  toast(`“${album.title}” is on your wall now`);
});

// ---------- Someone else's wall ----------

const visitTitle = $('#visit-title');

function renderVisit(title, note, { retry = false } = {}) {
  visitTitle.textContent = title;
  $('#visit-note').textContent = note;
  $('#visit-retry').hidden = !retry;
}

function visitNote({ albums, asked }) {
  const mine = albums.filter((a) => state.library.some((b) => b.itunesId === a.itunesId)).length;
  const lost = asked - albums.length;
  return [
    plural(albums.length, 'album'),
    mine ? `${mine} you also have` : '',
    lost ? `${lost} not in Apple’s catalogue here` : '',
  ].filter(Boolean).join(' · ');
}

let visitSeq = 0;
async function openVisit() {
  const link = readLink(location.hash);
  const seq = ++visitSeq;
  if (!link) {
    if (state.visit) showShelf(state.shelf);
    return;
  }
  const { ids, ratings, name, queue, country } = link;
  const title = wallTitle(name, queue);
  player.stop();
  document.querySelectorAll('dialog[open]').forEach((d) => d.close());
  state.current = null;
  state.visit = { name, queue, country, asked: ids.length, albums: [] };
  refreshWall(null);
  if (!ids.length) {
    renderVisit('This link is damaged', 'It may have been cut when it was copied. Ask for it again.');
    return;
  }
  renderVisit(title, 'Opening…');
  let albums = [];
  try {
    albums = await src.lookupAlbums(ids, country);
  } catch { /* said below */ }
  if (seq !== visitSeq) return;
  if (!albums.length) {
    renderVisit(title, 'Couldn’t load the albums. Check your internet connection, or try again in a minute.', { retry: true });
    say('Couldn’t load the albums. Check your internet connection, or try again in a minute.');
    return;
  }
  state.visit.albums = albums.map((a) => ({ ...a, country, theirs: ratings[ids.indexOf(a.itunesId)], rating: 0, blurb: null, blurbTried: false, colors: null }));
  renderVisit(title, visitNote(state.visit));
  refreshWall(state.visit.albums[0].id);
  visitTitle.focus({ preventScroll: true });
}

function renderKeep(album) {
  const { visit } = state;
  const here = state.library.find((a) => a.itunesId === album.itunesId);
  const stars = album.theirs ? `${visit.name || 'They'} gave it ${plural(album.theirs, 'star')}` : '';
  const where = here ? (shelfOf(here) === 'wall' ? 'It’s on your wall too' : 'It’s in your To listen') : '';
  $('#i-theirs').textContent = [stars, where].filter(Boolean).join(' · ') || 'New to you? Keep it for later.';
  $('#i-keep').textContent = here ? 'Added' : 'I want to hear it';
  $('#i-keep').setAttribute('aria-disabled', String(Boolean(here)));
}

$('#i-keep').addEventListener('click', async (e) => {
  const album = state.current;
  const btn = e.currentTarget;
  if (!album || !state.visit || isOff(btn)) return;
  btn.setAttribute('aria-disabled', 'true');
  btn.textContent = 'Adding…';
  const ok = await addAlbum(album.itunesId, { quiet: true, shelf: 'queue', country: album.country });
  toast(ok ? `Added “${album.title}” to To listen` : 'Couldn’t add the album. Check your internet connection.');
  if (!state.visit) return;
  $('#visit-note').textContent = visitNote(state.visit);
  if (state.current) renderKeep(state.current);
});

$('#visit-leave').addEventListener('click', () => {
  visitSeq += 1; // an answer still on its way is no longer wanted
  history.replaceState(null, '', location.pathname + location.search);
  showShelf(state.shelf);
  if (state.current) flow.focus();
  else $('#empty [data-action="add"]').focus();
});
$('#visit-retry').addEventListener('click', openVisit);
window.addEventListener('hashchange', openVisit);

// ---------- Sharing ----------

const shareSheet = $('#share-sheet');
const share = { albums: [], centre: 0, format: 'post', link: null, file: null, preview: '' };
const APP_URL = location.origin + location.pathname.replace(/index\.html$/, '');

function openShare() {
  const queue = state.shelf === 'queue';
  share.albums = sorted();
  share.centre = Math.max(0, flow.center);
  $('#share-title').textContent = queue ? 'Share your To listen list' : 'Share your wall';
  $('#share-name').value = store.pref('shareName') || '';
  $('#share-stars-row').hidden = queue || !share.albums.some((a) => a.rating);
  $('#share-stars').checked = store.pref('shareStars') === '1';
  $('#share-send-link').hidden = !navigator.share;
  shareSheet.showModal();
  refreshShare();
}

const shareName = () => cleanName($('#share-name').value);
const shareStars = () => !$('#share-stars-row').hidden && $('#share-stars').checked;

// The link and the picture are made ahead: browsers open the share menu only right after a tap.
function refreshShare() {
  const queue = state.shelf === 'queue';
  share.link = writeLink(APP_URL, share.albums, { name: shareName(), stars: shareStars(), queue, country: src.COUNTRY });
  const { shared, left } = share.link;
  $('#share-link-note').textContent = shared.length
    ? `Opens ${plural(shared.length, 'album')} on any phone or computer, with nothing to install.${left ? ` ${left} left out: a link holds up to 200 albums from Apple’s catalogue.` : ''}`
    : 'None of these albums is in Apple’s catalogue, so a link can’t hold them.';
  for (const id of ['#share-send-link', '#share-copy-link']) $(id).disabled = !shared.length;
  drawPicture();
}

let pictureSeq = 0;
async function drawPicture() {
  const seq = ++pictureSeq;
  const buttons = ['#share-send-picture', '#share-save-picture'].map($);
  share.file = null;
  buttons.forEach((b) => b.setAttribute('aria-disabled', 'true'));
  const centre = share.albums[share.centre];
  const words = describePicture({ name: shareName(), queue: state.shelf === 'queue', albums: share.albums, centre });
  let blob = null;
  try {
    if (!centre.colors) centre.colors = await extractColors(centre.artwork);
    blob = await toPng(await drawWall({
      albums: share.albums, centre: share.centre, format: share.format, stars: shareStars(),
      title: wallTitle(shareName(), state.shelf === 'queue'), subtitle: plural(share.albums.length, 'album'),
      address: APP_URL.replace(/^https?:\/\/|\/$/g, ''),
    }));
  } catch { /* said below */ }
  if (seq !== pictureSeq) return;
  const img = $('#share-preview');
  $('#share-drawing').hidden = Boolean(blob);
  img.hidden = !blob;
  if (!blob) { $('#share-drawing').textContent = 'This browser couldn’t draw the picture.'; return; }
  URL.revokeObjectURL(share.preview);
  share.preview = URL.createObjectURL(blob);
  share.file = new File([blob], `Spinwall ${share.format} ${isoDate(Date.now())}.png`, { type: 'image/png' });
  img.src = share.preview;
  img.alt = words;
  img.dataset.format = share.format;
  $('#share-send-picture').hidden = !navigator.canShare?.({ files: [share.file] });
  buttons.forEach((b) => b.setAttribute('aria-disabled', 'false'));
}

async function send(data) {
  try {
    await navigator.share(data);
  } catch (err) {
    if (err.name !== 'AbortError') toast('Couldn’t open the share menu. Copy or save it instead.'); // closing the menu is not a failure
  }
}

async function copy(text, done) {
  try {
    await navigator.clipboard.writeText(text);
    toast(done);
  } catch {
    prompt('Copy this:', text); // no access to the clipboard: let the person copy it by hand
  }
}

function download(blob, name) {
  const url = URL.createObjectURL(blob);
  const a = Object.assign(document.createElement('a'), { href: url, download: name });
  document.body.append(a);
  a.click();
  a.remove();
  setTimeout(() => URL.revokeObjectURL(url), 10000);
}

let shareTimer = 0;
$('#share-name').addEventListener('input', () => {
  store.pref('shareName', shareName());
  clearTimeout(shareTimer);
  shareTimer = setTimeout(refreshShare, 300);
});
$('#share-name').addEventListener('change', () => { clearTimeout(shareTimer); refreshShare(); });
$('#share-stars').addEventListener('change', (e) => { store.pref('shareStars', e.target.checked ? '1' : '0'); refreshShare(); });
$('#share-format').addEventListener('click', (e) => {
  const b = e.target.closest('[data-format]');
  if (!b || b.dataset.format === share.format) return;
  share.format = b.dataset.format;
  $('#share-format').dataset.tab = share.format;
  $('#share-format').querySelectorAll('[data-format]').forEach((o) => {
    o.setAttribute('aria-checked', String(o === b));
    o.tabIndex = o === b ? 0 : -1;
  });
  drawPicture();
});
arrowKeys($('#share-format'), '[data-format]', nextTab);
$('#share-send-link').addEventListener('click', () => send({ title: wallTitle(shareName(), state.shelf === 'queue'), url: share.link.url }));
$('#share-copy-link').addEventListener('click', () => copy(share.link.url, 'Link copied'));
$('#share-copy-words').addEventListener('click', () => copy($('#share-preview').alt, 'Description copied'));
$('#share-send-picture').addEventListener('click', () => share.file && send({ files: [share.file] }));
$('#share-save-picture').addEventListener('click', () => { if (share.file) { download(share.file, share.file.name); toast('Picture saved'); } });
$('#btn-share').addEventListener('click', openShare);

// ---------- Adding albums ----------

async function addAlbum(itunesId, { quiet = false, shelf = state.shelf, country } = {}) {
  const existing = state.library.find((a) => a.itunesId === itunesId);
  if (existing) {
    // Adding to the wall an album from "To listen" means it has been heard.
    if (shelfOf(existing) === 'queue' && shelf === 'wall') {
      const stats = statsFor(existing);
      update(existing, { shelf: 'wall', addedAt: new Date().toISOString(), listenedOn: isoDate(stats ? stats.last : Date.now()) });
      if (!quiet) { refreshWall(existing.id); toast(`Moved “${existing.title}” to your wall`); }
      return true;
    }
    if (!quiet) {
      if (shelfOf(existing) === state.shelf) refreshWall(existing.id);
      toast(shelfOf(existing) === 'wall' ? 'Already on your wall' : 'Already on your list');
    }
    return true;
  }
  try {
    const data = await src.lookupAlbum(itunesId, country);
    const album = { ...data, shelf, addedAt: new Date().toISOString(), rating: 0, note: '', listenedOn: '', blurb: null, blurbTried: false, colors: null };
    const stats = statsFor(album);
    album.listenedOn = isoDate(stats ? stats.last : Date.now());
    state.library.push(album);
    saveLibrary();
    if (!quiet) {
      refreshWall(album.id);
      toast(shelf === 'queue' ? `Added “${album.title}” to To listen` : `Added “${album.title}”`);
    }
    return true;
  } catch {
    if (!quiet) toast('Couldn’t add the album. Check your internet connection.');
    return false;
  }
}

const CLASSICS = [
  ['Radiohead', 'OK Computer'], ['Fleetwood Mac', 'Rumours'], ['Miles Davis', 'Kind of Blue'],
  ['Amy Winehouse', 'Back to Black'], ['Pink Floyd', 'The Dark Side of the Moon'], ['Daft Punk', 'Random Access Memories'],
  ['Nirvana', 'Nevermind'], ['Lauryn Hill', 'The Miseducation of Lauryn Hill'], ['Kendrick Lamar', 'To Pimp a Butterfly'],
];

async function addClassics(btn) {
  btn.disabled = true;
  let added = 0;
  for (const [artist, title] of CLASSICS) {
    btn.textContent = `Adding ${added + 1} of ${CLASSICS.length}…`;
    try {
      const hit = await src.findAlbum(artist, title);
      if (hit && await addAlbum(hit.itunesId, { quiet: true, shelf: 'wall' })) added += 1;
    } catch { /* skip this one */ }
  }
  btn.disabled = false;
  btn.textContent = 'Try it with a few classics';
  if (!added) { toast('Couldn’t reach the catalogue. Check your internet connection.'); return; }
  const list = sorted();
  refreshWall(list[Math.floor(list.length / 2)].id);
  toast(`Added ${plural(added, 'album')}. Swipe to browse!`);
}

// Add sheet
const addSheet = $('#add-sheet');
const searchInput = $('#search-input');
const searchResults = $('#search-results');
const recentResults = $('#recent-results');

const message = (title, text, button = '') =>
  `<li class="message">${title ? `<strong>${esc(title)}</strong>` : ''}${esc(text)}${button}</li>`;
const NOTE_ICON = '<span class="ph"><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M9 18V5l11-2v13"/><circle cx="6" cy="18" r="3"/><circle cx="17" cy="16" r="3"/></svg></span>';

function openAdd(tab = 'search') {
  const queue = state.shelf === 'queue';
  $('#add-title').textContent = queue ? 'Add to To listen' : 'Add to your wall';
  $('#add-sheet .segmented').hidden = queue; // history only suggests albums already heard
  if (queue) tab = 'search';
  selectTab(tab);
  if (!addSheet.open) addSheet.showModal();
  if (tab === 'search') {
    if (!searchInput.value) searchResults.innerHTML = message('Find an album', 'Type the name of an album or an artist.');
    setTimeout(() => searchInput.focus(), 60);
  }
}

function selectTab(tab) {
  const recent = tab === 'recent';
  $('#add-sheet .segmented').dataset.tab = tab;
  for (const [id, on] of [['#tab-search', !recent], ['#tab-recent', recent]]) {
    $(id).setAttribute('aria-selected', String(on));
    $(id).tabIndex = on ? 0 : -1;
  }
  $('#pane-search').hidden = recent;
  $('#pane-recent').hidden = !recent;
  if (recent) renderRecent();
}
arrowKeys($('#add-sheet .segmented'), '[role="tab"]', (all, i, step) => {
  const tab = all[(i + step + all.length) % all.length];
  selectTab(tab.id === 'tab-recent' ? 'recent' : 'search'); // unlike a click, leaves the focus on the tab
  return tab;
});
$('#tab-search').addEventListener('click', () => openAdd('search'));
$('#tab-recent').addEventListener('click', () => selectTab('recent'));

let searchTimer = 0;
let searchSeq = 0;
searchInput.addEventListener('input', () => {
  clearTimeout(searchTimer);
  searchTimer = setTimeout(runSearch, 350);
});
searchInput.addEventListener('keydown', (e) => {
  if (e.key === 'Enter') { clearTimeout(searchTimer); runSearch(); }
});

// What the Add button says for a search result, given where the album already is.
function addButtonState(itunesId, title) {
  const existing = state.library.find((a) => a.itunesId === itunesId);
  if (!existing) return { label: 'Add', done: false, aria: `Add ${title}` };
  const where = shelfOf(existing);
  if (where === state.shelf) return { label: 'Added', done: true, aria: `Added: ${title}` };
  if (where === 'queue') return { label: 'Move to wall', done: false, aria: `Move to wall: ${title}` };
  return { label: 'On your wall', done: true, aria: `On your wall: ${title}` };
}

async function runSearch() {
  const term = searchInput.value.trim();
  const seq = ++searchSeq;
  if (!term) { searchResults.innerHTML = message('Find an album', 'Type the name of an album or an artist.'); return; }
  searchResults.innerHTML = message('', 'Searching…');
  try {
    const list = await src.smartSearch(term);
    if (seq !== searchSeq) return;
    say(list.length ? `${plural(list.length, 'album')} found` : 'No albums found');
    searchResults.innerHTML = list.length
      ? list.map((r) => {
        const { label, done, aria } = addButtonState(r.itunesId, r.title);
        return `<li class="row">
          <img src="${esc(r.thumb)}" alt="" loading="lazy">
          <div class="txt"><strong>${esc(r.title)}</strong><span>${esc([r.artist, r.year].filter(Boolean).join(' · '))}</span></div>
          <button class="pill-btn add-btn${done ? ' done' : ''}" type="button" data-add="${r.itunesId}" data-title="${esc(r.title)}" ${done ? 'aria-disabled="true"' : ''} aria-label="${esc(aria)}">${label}</button>
        </li>`;
      }).join('')
      : message('No albums found', 'Check the spelling, or try the artist’s name.');
  } catch {
    if (seq !== searchSeq) return;
    say('Can’t search right now. Check your internet connection and try again.');
    searchResults.innerHTML = message('Can’t search right now', 'Check your internet connection and try again.');
  }
}

// `aria-disabled`, not `disabled`: a disabled button would drop the keyboard focus out of the list.
function setAddButton(b, { label, done, aria }) {
  b.textContent = label;
  b.classList.toggle('done', done);
  b.setAttribute('aria-disabled', String(done || label === 'Adding…'));
  b.setAttribute('aria-label', aria);
}
const isOff = (b) => b.getAttribute('aria-disabled') === 'true';

searchResults.addEventListener('click', async (e) => {
  const b = e.target.closest('[data-add]');
  if (!b || isOff(b)) return;
  const id = Number(b.dataset.add);
  const { title } = b.dataset;
  setAddButton(b, { label: 'Adding…', done: false, aria: `Adding… ${title}` });
  await addAlbum(id);
  setAddButton(b, addButtonState(id, title));
});

// Recently played: albums from the imported history, most recent first.
let suggestions = [];
function recentAlbums() {
  const groups = new Map();
  for (const m of historySources()) {
    for (const [key, e] of Object.entries(m)) {
      let { al: album, ar: artist } = e;
      if (!album) {
        const r = state.history.resolved[key];
        if (!r) continue;
        ({ album, artist } = r);
      }
      const gk = `${src.norm(artist)}|${src.norm(album)}`;
      let g = groups.get(gk);
      if (!g) groups.set(gk, (g = { artist, album, last: 0, counts: new Map() }));
      g.last = Math.max(g.last, e.l);
      g.counts.set(key, Math.max(g.counts.get(key) || 0, e.c));
    }
  }
  const keys = (shelf) => new Set(onShelf(shelf).map((a) => `${src.norm(a.artist)}|${src.norm(a.title)}`));
  const onWall = keys('wall');
  const queued = keys('queue');
  return [...groups.entries()]
    .map(([gk, g]) => ({
      artist: g.artist, album: g.album, last: g.last,
      plays: [...g.counts.values()].reduce((s, c) => s + c, 0),
      added: onWall.has(gk), queued: queued.has(gk),
    }))
    .sort((a, b) => b.last - a.last)
    .slice(0, 80);
}

function renderRecent() {
  if (!hasHistory()) {
    recentResults.innerHTML = message(
      'No listening history yet',
      'Import your Spotify history or connect Last.fm in Settings. The albums you play will show up here.',
      '<br><button class="pill-btn small" type="button" data-action="settings">Open Settings</button>',
    );
    return;
  }
  suggestions = recentAlbums();
  recentResults.innerHTML = suggestions.length
    ? suggestions.map((s, i) => `<li class="row">${NOTE_ICON}
        <div class="txt"><strong>${esc(s.album)}</strong><span>${esc(s.artist)} · ${plural(s.plays, 'play')} · ${relative(s.last)}</span></div>
        <button class="pill-btn add-btn${s.added ? ' done' : ''}" type="button" data-suggest="${i}" ${s.added ? 'aria-disabled="true"' : ''} aria-label="${s.added ? 'Added:' : s.queued ? 'Move to wall:' : 'Add'} ${esc(s.album)}">${s.added ? 'Added' : s.queued ? 'Move to wall' : 'Add'}</button>
      </li>`).join('')
    : message('Finding your albums…', 'This takes a moment the first time.');
  resolveMissingAlbums();
}

recentResults.addEventListener('click', async (e) => {
  const b = e.target.closest('[data-suggest]');
  if (!b || isOff(b)) return;
  const s = suggestions[Number(b.dataset.suggest)];
  setAddButton(b, { label: 'Adding…', done: false, aria: `Adding… ${s.album}` });
  let hit = null;
  try { hit = await src.findAlbum(s.artist, s.album); } catch { /* handled below */ }
  if (!hit) {
    // Not an exact match in the catalogue: let the person pick it from a search.
    searchInput.value = `${s.artist} ${s.album}`;
    openAdd('search');
    runSearch();
    return;
  }
  const ok = await addAlbum(hit.itunesId);
  setAddButton(b, { label: ok ? 'Added' : 'Add', done: ok, aria: `${ok ? 'Added:' : 'Add'} ${s.album}` });
});

// The shorter Spotify file has no album names, so recent songs are looked up
// in the catalogue a few at a time.
let resolving = false;
async function resolveMissingAlbums() {
  if (resolving) return;
  const pending = historySources()
    .flatMap((m) => Object.entries(m))
    .filter(([key, e]) => !e.al && !(key in state.history.resolved))
    .sort((a, b) => b[1].l - a[1].l)
    .slice(0, 20);
  if (!pending.length) return;
  resolving = true;
  for (const [key, e] of pending) {
    try {
      state.history.resolved[key] = (await src.searchSong(e.ar, e.t)) || false;
    } catch {
      break;
    }
    await new Promise((r) => setTimeout(r, 250));
  }
  resolving = false;
  saveHistory();
  if (addSheet.open && !$('#pane-recent').hidden) renderRecent();
}

// ---------- Settings ----------

const settingsSheet = $('#settings-sheet');

function renderSettings() {
  const sp = state.history.spotify;
  const years = [...new Set([sp.first, sp.last].map((ms) => new Date(ms).getFullYear()))].join('–');
  $('#spotify-status').textContent = sp.plays ? `${plural(sp.plays, 'play')} · ${years}` : 'Not imported yet';

  const lf = state.history.lastfm;
  const userInput = $('#lastfm-user');
  const button = $('#lastfm-sync');
  if (!src.lastfmAvailable()) {
    $('#lastfm-status').textContent = 'Coming soon: it will keep up with what you play on Spotify.';
    $('#lastfm-form').hidden = true;
    $('#lastfm-form').nextElementSibling.hidden = true;
  } else {
    if (!userInput.value) userInput.value = lf.user;
    button.textContent = lf.user && lf.user === userInput.value.trim() ? 'Update' : 'Connect';
    $('#lastfm-status').textContent = lf.user
      ? `${plural(lf.plays, 'play')} · updated ${relative(lf.syncedAt)}`
      : 'Keeps up with what you play on Spotify';
  }
  $('#sort-select').value = state.sort;
}

// Plays stored by an older version may sit under keys the app no longer uses.
function repairHistory() {
  let dropped = 0;
  for (const source of [state.history.spotify, state.history.lastfm]) {
    const fixed = src.repairKeys(source.tracks);
    // Last.fm is asked again from the start; Spotify files have to be picked again.
    if (fixed.dropped && source === state.history.lastfm) {
      state.history.lastfm = { ...emptyHistory().lastfm, user: source.user };
      saveHistory();
      continue;
    }
    source.tracks = fixed.tracks;
    source.plays = Math.max(0, source.plays - fixed.dropped);
    dropped += fixed.dropped;
  }
  if (!dropped) return;
  state.history.resolved = Object.fromEntries(Object.entries(state.history.resolved).filter(([k]) => !/^\||\|$/.test(k)));
  saveHistory();
  toast('Songs in other alphabets were counted as one. Import your Spotify files again to fix them.');
}

function afterHistoryChange() {
  saveHistory();
  renderSettings();
  if (state.current) renderStats(state.current);
  flow.refreshBack();
}

$('#spotify-file').addEventListener('change', async (e) => {
  const files = [...e.target.files];
  e.target.value = '';
  const sp = state.history.spotify;
  let added = 0;
  let read = 0;
  const problems = [];
  for (const file of files) {
    try {
      const id = `${file.name}|${file.size}`;
      let plays = src.parseSpotify(JSON.parse(await file.text()));
      // A file imported before 0.2.1 has no play times: only the songs it had mixed up are read again.
      if (sp.files.includes(id)) plays = plays.filter(src.wasMixedUp);
      else sp.files.push(id);
      const fresh = src.addNewPlays(plays, sp.tracks);
      for (const p of fresh) {
        sp.first = sp.first ? Math.min(sp.first, p.ts) : p.ts;
        sp.last = Math.max(sp.last, p.ts);
      }
      sp.plays += fresh.length;
      added += fresh.length;
      read += 1;
    } catch (err) {
      problems.push(err instanceof SyntaxError ? 'That file couldn’t be read. Pick a .json file from Spotify.' : err.message);
    }
  }
  if (read) afterHistoryChange();
  const left = problems.length ? `. ${plural(problems.length, 'file')} couldn’t be read` : '';
  if (added) toast(`Imported ${plural(added, 'play')}${left}`);
  else if (read) toast(`Those plays were already imported${left}`);
  else if (problems.length) toast(problems[0]);
});

let syncing = false;
async function syncLastfm({ quiet = false } = {}) {
  const user = $('#lastfm-user').value.trim() || state.history.lastfm.user;
  if (!user || syncing || !src.lastfmAvailable()) return;
  syncing = true;
  const status = $('#lastfm-status');
  let lf = state.history.lastfm;
  if (lf.user.toLowerCase() !== user.toLowerCase()) lf = state.history.lastfm = { tracks: {}, user, plays: 0, last: 0, syncedAt: 0 };
  try {
    const plays = await src.fetchLastfm(user, lf.last, (page, pages) => {
      if (!quiet) status.textContent = `Fetching your plays… ${Math.round((page / pages) * 100)}%`;
    });
    src.aggregate(plays, lf.tracks);
    lf.plays += plays.length;
    lf.last = plays.reduce((m, p) => Math.max(m, p.ts), lf.last);
    lf.user = user;
    lf.syncedAt = Date.now();
    store.pref('lastfmUser', user);
    afterHistoryChange();
    if (!quiet) toast(plays.length ? `Added ${plural(plays.length, 'play')} from Last.fm` : 'You’re up to date');
  } catch (err) {
    renderSettings();
    if (!quiet) toast(err.message || 'Couldn’t reach Last.fm. Try again later.');
  } finally {
    syncing = false;
  }
}
$('#lastfm-form').addEventListener('submit', (e) => { e.preventDefault(); syncLastfm(); });

$('#sort-select').addEventListener('change', (e) => {
  state.sort = store.pref('sort', e.target.value);
  refreshWall(state.current?.id);
});

$('#export-btn').addEventListener('click', () => {
  const data = { app: 'spinwall', version: 1, exportedAt: new Date().toISOString(), library: state.library, history: state.history };
  download(new Blob([JSON.stringify(data)], { type: 'application/json' }), `Spinwall backup ${isoDate(Date.now())}.json`);
});

$('#import-file').addEventListener('change', async (e) => {
  const file = e.target.files[0];
  e.target.value = '';
  if (!file) return;
  const backup = readBackup(await file.text());
  if (!backup) {
    toast('That isn’t a Spinwall backup');
    return;
  }
  const { library, history, skipped } = backup;
  if (!library.length && skipped) {
    toast('No album in that backup could be read');
    return;
  }
  const left = skipped ? ` ${skipped === 1 ? 'One damaged entry' : `${skipped} damaged entries`} will be left out.` : '';
  if (!confirm(`Replace your wall with this backup (${plural(library.length, 'album')})?${left}`)) return;
  state.library = library;
  state.history = history;
  repairHistory();
  saveLibrary();
  saveHistory();
  state.current = null;
  if (state.visit) $('#visit-leave').click();
  else refreshWall();
  renderSettings();
  toast('Backup restored');
});

// ---------- Wiring ----------

// The glass highlight follows the pointer or finger across each surface.
const GLASS = '.icon-btn, .pill-btn, .nav-btn, .glass, .sheet, .toast';
function followLight(e) {
  const el = e.target.closest?.(GLASS);
  if (!el) return;
  const r = el.getBoundingClientRect();
  el.style.setProperty('--mx', `${(((e.clientX - r.left) / r.width) * 100).toFixed(1)}%`);
  el.style.setProperty('--my', `${(((e.clientY - r.top) / r.height) * 100).toFixed(1)}%`);
}
document.addEventListener('pointermove', followLight, { passive: true });
document.addEventListener('pointerdown', followLight, { passive: true });

document.querySelectorAll('dialog').forEach((d) => {
  d.addEventListener('click', (e) => { if (e.target === d) d.close(); });
  d.querySelectorAll('[data-close]').forEach((b) => b.addEventListener('click', () => d.close()));
  // The focus returns to the button that opened the sheet, unless that button has gone meanwhile.
  d.addEventListener('close', () => { if (document.activeElement === document.body || d.contains(document.activeElement)) flow.focus(); });
});

$('#btn-add').addEventListener('click', () => openAdd(state.shelf === 'wall' && hasHistory() ? 'recent' : 'search'));
$('#btn-settings').addEventListener('click', () => { renderSettings(); settingsSheet.showModal(); });

document.addEventListener('click', (e) => {
  const play = e.target.closest('[data-play]');
  if (play) {
    player.toggle(flow.items[flow.center], Number(play.dataset.play));
    return;
  }
  const el = e.target.closest('[data-action]');
  if (!el) return;
  const actions = {
    add: () => openAdd('search'),
    demo: () => addClassics(el),
    prev: () => flow.prev(),
    next: () => flow.next(),
    unflip: () => flow.toggleFlip(false),
    nowplaying: () => player.toggle(player.album, player.index),
    settings: () => { addSheet.close(); renderSettings(); settingsSheet.showModal(); },
  };
  actions[el.dataset.action]?.();
});

async function init() {
  const [library, history] = await Promise.all([store.get('library'), store.get('history')]);
  state.library = Array.isArray(library) ? library : [];
  if (history) state.history = { ...emptyHistory(), ...history };
  if (!state.history.lastfm.user) state.history.lastfm.user = store.pref('lastfmUser') || '';
  repairHistory();
  paint(null);
  if (readLink(location.hash)) openVisit();
  else refreshWall(store.pref(`center.${state.shelf}`) || store.pref('center'));
  renderSettings();
  // Keep Last.fm plays current without asking, at most once an hour.
  if (state.history.lastfm.user && Date.now() - state.history.lastfm.syncedAt > 3600000) syncLastfm({ quiet: true });
  // Ask the browser not to clear the wall when space runs low.
  navigator.storage?.persist?.().catch(() => {});
}

if ('serviceWorker' in navigator && (location.protocol === 'https:' || ['localhost', '127.0.0.1'].includes(location.hostname))) {
  navigator.serviceWorker.register('sw.js').catch(() => {});
}

init();
