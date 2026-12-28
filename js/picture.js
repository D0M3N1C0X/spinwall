// Draws the wall as a picture to post: the centred cover facing you, its neighbours turned away as in the
// app, and the rest of the wall in rows below. Everything is drawn here, in the browser, on a canvas.

export const FORMATS = {
  post: { width: 1080, height: 1350, label: 'Post' },
  story: { width: 1080, height: 1920, label: 'Story' },
};

const FONT = '-apple-system, BlinkMacSystemFont, "SF Pro Display", "Helvetica Neue", Helvetica, Arial, sans-serif';
const M = 72; // margin
const SIDE = 2; // neighbours on each side of the centre: a third would fall outside the picture
const FACE = 600; // pixels of a cover before it is placed

const canvasOf = (width, height) => Object.assign(document.createElement('canvas'), { width, height });

function loadCover(url, size) {
  return new Promise((resolve) => {
    if (!url) { resolve(null); return; }
    const img = new Image();
    img.crossOrigin = 'anonymous'; // a canvas that has drawn anything else cannot be saved
    img.onload = () => resolve(img);
    img.onerror = () => resolve(null);
    img.src = url.replace(/\/\d+x\d+bb\.jpg$/, `/${size}x${size}bb.jpg`);
  });
}

// Shortens a line until it fits.
function fit(ctx, text, width) {
  if (ctx.measureText(text).width <= width) return text;
  const chars = [...text];
  while (chars.length && ctx.measureText(`${chars.join('')}…`).width > width) chars.pop();
  return `${chars.join('').trimEnd()}…`;
}

function wrap(ctx, text, width, lines) {
  const out = [];
  let line = '';
  const words = text.split(/\s+/);
  while (words.length) {
    const longer = line ? `${line} ${words[0]}` : words[0];
    if (!line || ctx.measureText(longer).width <= width) { line = longer; words.shift(); continue; }
    if (out.length === lines - 1) { line = `${line} ${words.join(' ')}`; break; }
    out.push(line);
    line = '';
  }
  return [...out, line].map((l) => fit(ctx, l, width));
}

// A cover with its rounded corners, glossy edge and the shade it takes when turned away.
function face(img, album, shade) {
  const c = canvasOf(FACE, FACE);
  const ctx = c.getContext('2d');
  ctx.beginPath();
  ctx.roundRect(0, 0, FACE, FACE, 18);
  ctx.clip();
  if (img) {
    // Fill the square and keep the proportions, as `object-fit: cover` does.
    const s = Math.min(img.naturalWidth, img.naturalHeight);
    ctx.drawImage(img, (img.naturalWidth - s) / 2, (img.naturalHeight - s) / 2, s, s, 0, 0, FACE, FACE);
  } else {
    ctx.fillStyle = '#33333b';
    ctx.fillRect(0, 0, FACE, FACE);
    ctx.fillStyle = '#fff';
    ctx.font = `700 54px ${FONT}`;
    wrap(ctx, album.title, FACE - 96, 5).forEach((l, i) => ctx.fillText(l, 48, 100 + i * 64));
  }
  const gloss = ctx.createLinearGradient(0, 0, FACE * 0.42, FACE * 0.9);
  gloss.addColorStop(0, 'rgba(255,255,255,0.16)');
  gloss.addColorStop(0.4, 'rgba(255,255,255,0)');
  ctx.fillStyle = gloss;
  ctx.fillRect(0, 0, FACE, FACE);
  if (shade) { ctx.fillStyle = `rgba(0,0,0,${shade})`; ctx.fillRect(0, 0, FACE, FACE); }
  ctx.strokeStyle = 'rgba(255,255,255,0.28)';
  ctx.lineWidth = 3;
  ctx.beginPath();
  ctx.roundRect(1.5, 1.5, FACE - 3, FACE - 3, 17);
  ctx.stroke();
  return c;
}

// A canvas has no perspective, so a turned cover is drawn as upright strips one pixel wide, each as tall as
// it would look from where you stand. Same angle and distances as the wall (js/coverflow.js).
function drawTurned(ctx, img, { cx, cy, size, d }) {
  const t = Math.min(Math.abs(d), 1);
  const s = Math.sign(d);
  const eye = size * 3.3;
  const angle = (-s * t * 64 * Math.PI) / 180;
  const x0 = s * (t * size * 0.7 + Math.max(Math.abs(d) - 1, 0) * size * 0.24);
  const z0 = -t * size * 0.62;
  // u: from -0.5 (left edge) to 0.5 (right edge)
  const at = (u) => {
    const k = eye / (eye - (z0 - Math.sin(angle) * u * size));
    return { x: cx + (x0 + Math.cos(angle) * u * size) * k, k };
  };
  const [left, right] = [at(-0.5).x, at(0.5).x];
  for (let x = Math.floor(left); x < right; x++) {
    const from = Math.max(x, left);
    const to = Math.min(x + 1, right);
    if (to <= from) continue;
    const u = uAt(((from + to) / 2 - cx) / size);
    const h = size * at(u).k;
    ctx.globalAlpha = to - from;
    ctx.drawImage(img, Math.min(FACE - 1, Math.max(0, (u + 0.5) * FACE)), 0, 1, FACE, x, cy - h / 2, 1, h);
  }
  ctx.globalAlpha = 1;

  // Which point of the cover shows at a given x: the perspective above, solved for u.
  function uAt(px) {
    const e = eye / size;
    const [xs, zs] = [x0 / size, z0 / size];
    return (px * (e - zs) - xs * e) / (Math.cos(angle) * e - px * Math.sin(angle));
  }
}

function backdrop(ctx, w, h, colors) {
  const [top, bottom, base] = (colors || [[70, 66, 92], [38, 34, 52], [20, 20, 24]]).map((c) => c.join(','));
  ctx.fillStyle = `rgb(${base})`;
  ctx.fillRect(0, 0, w, h);
  for (const [x, y, r, c] of [[w * 0.1, 0, h * 0.75, top], [w, h, h * 0.7, bottom], [w * 0.5, h * 0.36, w * 0.75, top]]) {
    const g = ctx.createRadialGradient(x, y, 0, x, y, r);
    g.addColorStop(0, `rgba(${c},0.95)`);
    g.addColorStop(1, `rgba(${c},0)`);
    ctx.fillStyle = g;
    ctx.fillRect(0, 0, w, h);
  }
  const dark = ctx.createLinearGradient(0, h * 0.4, 0, h);
  dark.addColorStop(0, 'rgba(8,8,12,0)');
  dark.addColorStop(1, 'rgba(8,8,12,0.55)');
  ctx.fillStyle = dark;
  ctx.fillRect(0, 0, w, h);
}

function star(ctx, x, y, r) {
  ctx.beginPath();
  for (let i = 0; i < 10; i++) {
    const a = (Math.PI * i) / 5 - Math.PI / 2;
    const q = i % 2 ? r * 0.45 : r;
    ctx.lineTo(x + Math.cos(a) * q, y + Math.sin(a) * q);
  }
  ctx.closePath();
  ctx.fill();
}

// → a canvas. `centre` is the position of the cover that faces you.
export async function drawWall({ albums, centre, format = 'post', title, subtitle, stars = false, address }) {
  const { width: W, height: H } = FORMATS[format];
  const canvas = canvasOf(W, H);
  const ctx = canvas.getContext('2d');
  const inFlow = albums.map((a, i) => ({ a, d: i - centre })).filter(({ d }) => Math.abs(d) <= SIDE);
  const rest = albums.filter((a, i) => Math.abs(i - centre) > SIDE);

  backdrop(ctx, W, H, albums[centre].colors);

  // Heading
  const story = format === 'story';
  const topY = story ? 230 : 112; // a story keeps its first lines clear of the name and buttons of the app showing it
  ctx.fillStyle = '#fff';
  ctx.textAlign = 'left';
  ctx.font = `700 68px ${FONT}`;
  const heading = wrap(ctx, title, W - M * 2, 2);
  heading.forEach((l, i) => ctx.fillText(l, M, topY + i * 76));
  const underTitle = topY + (heading.length - 1) * 76;
  ctx.font = `500 34px ${FONT}`;
  ctx.fillStyle = 'rgba(255,255,255,0.82)';
  ctx.fillText(fit(ctx, subtitle, W - M * 2), M, underTitle + 54);

  // How much room the rows get decides how big the wall can be
  const footY = H - (story ? 210 : 74);
  const COLS = 8;
  const GAP = 12;
  const tile = (W - M * 2 - GAP * (COLS - 1)) / COLS;
  const rows = Math.min(story ? 4 : 2, Math.ceil(rest.length / COLS));
  const rowsTop = footY - 62 - rows * (tile + GAP) + GAP;
  const areaTop = underTitle + 54;
  const areaBottom = rows ? rowsTop : footY - 40;
  const captionH = 150;
  const size = Math.min(story ? 620 : 560, (areaBottom - areaTop - captionH - 90) / 1.12);
  const cy = areaTop + (areaBottom - areaTop - captionH) / 2 + 12;

  // Flow, farthest covers first
  const layer = canvasOf(W, H);
  const lctx = layer.getContext('2d');
  const images = await Promise.all(inFlow.map(({ a }) => loadCover(a.artwork, 600)));
  const faces = inFlow
    .map(({ a, d }, i) => ({ d, img: face(images[i], a, d ? Math.min(0.2 + Math.abs(d) * 0.08, 0.6) : 0) }))
    .sort((a, b) => Math.abs(b.d) - Math.abs(a.d));
  for (const { d, img } of faces) {
    if (!d) {
      lctx.save();
      lctx.shadowColor = 'rgba(0,0,0,0.55)';
      lctx.shadowBlur = 60;
      lctx.shadowOffsetY = 26;
      lctx.drawImage(img, W / 2 - size / 2, cy - size / 2, size, size);
      lctx.restore();
    } else {
      drawTurned(lctx, img, { cx: W / 2, cy, size, d });
    }
  }
  ctx.drawImage(layer, 0, 0);

  // Caption of the centred album
  const album = albums[centre];
  const showStars = stars && album.rating > 0;
  let y = cy + size / 2 + (showStars ? 62 : 74);
  ctx.textAlign = 'center';
  ctx.fillStyle = '#fff';
  ctx.font = `650 40px ${FONT}`;
  ctx.fillText(fit(ctx, album.title, W - M * 2), W / 2, y);
  ctx.font = `500 32px ${FONT}`;
  ctx.fillStyle = 'rgba(255,255,255,0.82)';
  y += 46;
  ctx.fillText(fit(ctx, album.artist, W - M * 2), W / 2, y);
  if (showStars) {
    y += 38;
    for (let i = 0; i < 5; i++) {
      ctx.fillStyle = i < album.rating ? '#ffd60a' : 'rgba(255,255,255,0.25)';
      star(ctx, W / 2 + (i - 2) * 42, y, 17);
    }
  }

  // The rest of the wall. The last place says how many did not fit.
  const places = rows * COLS;
  const over = rest.length > places ? rest.length - places + 1 : 0;
  const shown = rest.slice(0, over ? places - 1 : places);
  const small = await Promise.all(shown.map((a) => loadCover(a.artwork, 200)));
  const place = (i) => {
    const row = Math.floor(i / COLS);
    const inRow = Math.min(COLS, (over ? places : shown.length) - row * COLS); // a short last row is centred
    const left = (W - inRow * tile - (inRow - 1) * GAP) / 2;
    return [left + (i % COLS) * (tile + GAP), rowsTop + row * (tile + GAP)];
  };
  ctx.imageSmoothingQuality = 'high';
  shown.forEach((a, i) => ctx.drawImage(face(small[i], a, 0), ...place(i), tile, tile));
  if (over) {
    const [x, top] = place(places - 1);
    ctx.fillStyle = 'rgba(255,255,255,0.16)';
    ctx.beginPath();
    ctx.roundRect(x, top, tile, tile, 6);
    ctx.fill();
    ctx.fillStyle = '#fff';
    ctx.font = `700 36px ${FONT}`;
    ctx.fillText(`+${over}`, x + tile / 2, top + tile / 2 + 13);
  }

  // Foot
  ctx.textAlign = 'left';
  ctx.fillStyle = '#fff';
  ctx.font = `700 32px ${FONT}`;
  ctx.fillText('Spinwall', M, footY);
  ctx.textAlign = 'right';
  ctx.font = `500 28px ${FONT}`;
  ctx.fillStyle = 'rgba(255,255,255,0.82)';
  ctx.fillText(address, W - M, footY);
  return canvas;
}

export const toPng = (canvas) => new Promise((ok, fail) => {
  canvas.toBlob((blob) => (blob ? ok(blob) : fail(new Error('No picture'))), 'image/png');
});
