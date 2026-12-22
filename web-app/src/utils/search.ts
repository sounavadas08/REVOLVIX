import type { Track, Playlist } from '../types';

export function normalizeSearch(text: string) {
  return text.normalize('NFKC').toLowerCase().replace(/[^\p{L}\p{M}\p{N}]+/gu, ' ').trim();
}

export function indexLibrary(tracks: Track[]) {
  return tracks.filter(t => !t.id.startsWith('itunes:')).map(track => ({
    item: track, title: normalizeSearch(track.title),
    detail: normalizeSearch([track.artist, track.album, track.genre].join(' ')),
  }));
}

export function indexPlaylists(playlists: Playlist[]) {
  return playlists.map(item => ({
    item, title: normalizeSearch(item.name), detail: normalizeSearch(item.description),
  }));
}

// Compilation releases often add a film credit and reverse the artist order.
// Keep the provider's first match and preserve distinct mixes and edits.
export function distinctRecordings(tracks: Track[]) {
  const versions = new Map<string, number[]>();
  return tracks.filter(track => {
    if (!track.id.startsWith('jiosaavn:') || !track.duration) return true;
    const name = normalizeSearch(track.title.replace(/\s*\(from\s+["“].+["”]\)\s*$/i, ''));
    const artists = track.artist.split(',').map(normalizeSearch).sort().join(',');
    const key = name + '|' + artists;
    const lengths = versions.get(key) ?? [];
    if (lengths.some(seconds => Math.abs(seconds - track.duration) <= 2)) return false;
    lengths.push(track.duration);
    versions.set(key, lengths);
    return true;
  });
}

// Bound typo matching to one edit and avoid a distance matrix per word.
function oneEdit(a: string, b: string) {
  if (Math.abs(a.length - b.length) > 1) return false;
  let edits = 0;
  for (let i = 0, j = 0; i < a.length && j < b.length; i++, j++) {
    if (a[i] === b[j]) continue;
    if (++edits > 1) return false;
    if (a.length > b.length) j--;
    if (a.length < b.length) i--;
  }
  return true;
}

export function localMatches<T>(index: { item: T; title: string; detail: string }[], query: string) {
  const q = normalizeSearch(query);
  if (!q) return [];
  const terms = q.split(' ');
  const buckets: T[][] = [[], [], [], [], [], []];
  for (const { item, title, detail } of index) {
    if (title === q) buckets[0].push(item);
    else if (title.startsWith(q)) buckets[1].push(item);
    else if (title.includes(q)) buckets[2].push(item);
    else if (detail.includes(q)) buckets[3].push(item);
    else if (terms.every(t => title.includes(t) || detail.includes(t))) buckets[4].push(item);
    else if (q.length >= 4 && terms.some(t => t.length >= 4)) {
      const words = (title + ' ' + detail).split(' ');
      if (terms.every(t => words.some(w => w.includes(t) || (t.length >= 4 && oneEdit(t, w))))) {
        buckets[5].push(item);
      }
    }
  }
  return buckets.flat();
}

export function predict(query: string, history: string[], tracks: Track[], playlists: Playlist[]) {
  const q = normalizeSearch(query);
  if (!q) return [];
  const seen = new Set([q]);
  const choices: { value: string; label: string; priority: number }[] = [];
  function add(value: string, label: string) {
    const key = normalizeSearch(value);
    if (seen.has(key) || !key.includes(q)) return;
    seen.add(key);
    choices.push({ value, label, priority: key.startsWith(q) ? 0 : 1 });
  }
  for (const track of tracks.slice(0, 18)) {
    add(track.title, 'Song');
    for (const artist of track.artist.split(', ')) add(artist, 'Artist');
    add(track.album, 'Album');
  }
  for (const playlist of playlists.slice(0, 5)) add(playlist.name, 'Playlist');
  for (const item of history) add(item, 'Recent');
  return choices.sort((a, b) => a.priority - b.priority).slice(0, 5)
    .map(({ value, label }) => ({ value, label }));
}
