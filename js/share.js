// A wall as a link. There is no server to keep it on, so the link itself holds the list: Apple's catalogue
// number of each album, in order, and the name and stars if the person chose to add them. All of it comes
// after the #, the part of an address that browsers never send to a website.
//
//   #wall=nu4f8g-nu4f8h&from=it&stars=50&name=Ada&list=queue

export const MAX_ALBUMS = 200;
export const MAX_NAME = 40;

// Control characters go, and so do the marks that turn the direction of text: a name must not disguise what follows it.
export const cleanName = (s) => [...String(s ?? '')
  .replace(/[\p{Cc}\u200E\u200F\u2028-\u202E\u2066-\u2069]/gu, ' ')
  .replace(/\s+/g, ' ').trim()].slice(0, MAX_NAME).join('').trim();

const shareable = (a) => Number.isSafeInteger(a.itunesId) && a.itunesId > 0;

// → { url, shared, left }: the link, the albums in it, and how many did not fit or are not in Apple's catalogue.
export function writeLink(base, albums, { name = '', stars = false, queue = false, country = 'us' } = {}) {
  const shared = albums.filter(shareable).slice(0, MAX_ALBUMS);
  const q = new URLSearchParams({ wall: shared.map((a) => a.itunesId.toString(36)).join('-'), from: country });
  if (stars && shared.some((a) => a.rating)) q.set('stars', shared.map((a) => a.rating || 0).join(''));
  if (cleanName(name)) q.set('name', cleanName(name));
  if (queue) q.set('list', 'queue');
  return { url: `${base.split('#')[0]}#${q}`, shared, left: albums.length - shared.length };
}

// → { ids, ratings, name, queue, country }, or null when the address holds no wall. `ids` is empty when it
// holds a damaged one. Anyone can write such an address, so only numbers of the right shape get through.
export function readLink(hash) {
  const q = new URLSearchParams(String(hash).replace(/^#/, ''));
  if (!q.has('wall')) return null;
  const stars = q.get('stars') || '';
  const ids = [];
  const ratings = [];
  q.get('wall').split('-').forEach((part, i) => {
    const id = /^[0-9a-z]{1,9}$/.test(part) ? parseInt(part, 36) : 0;
    if (!id || ids.includes(id) || ids.length === MAX_ALBUMS) return;
    ids.push(id);
    ratings.push(/^[1-5]$/.test(stars[i]) ? Number(stars[i]) : 0);
  });
  const from = q.get('from') || '';
  return {
    ids, ratings, name: cleanName(q.get('name')), queue: q.get('list') === 'queue',
    country: /^[a-z]{2}$/.test(from) ? from : 'us',
  };
}

export function wallTitle(name, queue) {
  if (queue) return name ? `${name} wants to listen to` : 'To listen';
  return name ? `${name}’s wall` : 'A wall of albums';
}

// What the picture shows, in words, for whoever posts it and wants to add a description.
export function describePicture({ name, queue, albums, centre }) {
  const of = (a) => (a.artist ? `${a.title} by ${a.artist}` : a.title);
  const others = albums.filter((a) => a !== centre);
  const named = others.slice(0, 8).map(of);
  const more = others.length - named.length;
  if (more) named.push(`${more} more`);
  const list = named.length > 1 ? `${named.slice(0, -1).join(', ')} and ${named.at(-1)}` : named[0];
  return `${wallTitle(name, queue)}: ${albums.length} album cover${albums.length === 1 ? '' : 's'}. In the centre, ${of(centre)}.${list ? ` Around it: ${list}.` : ''}`;
}
