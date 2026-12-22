import type { Listen, Track } from '../types';

export const historyLimit = 200;

export function rememberSearch(previous: string[], value: string) {
  const q = value.trim().replace(/\s+/g, ' ');
  if (!q || q.length > 250) return previous;
  return [q, ...previous.filter(x => x.toLowerCase() !== q.toLowerCase())].slice(0, 50);
}

export function recentTracks(entries: Listen[]) {
  return [...new Set(entries.map(item => item.trackId))].slice(0, 40);
}

export function canPlay(t: Track) {
  return !t.metadataOnly && !!(t.audioUrl || (t.source === 'archive' && t.archiveIdentifier));
}

// Map the selected row into the playable subset, not the other way around.
export function prepareQueue(list: Track[], selected: number) {
  if (!list[selected] || !canPlay(list[selected])) return null;
  const tracks = list.filter(canPlay);
  const index = list.slice(0, selected).filter(canPlay).length;
  return { tracks, index };
}

export function moveUpcoming(queue: Track[], current: number, from: number, delta: -1 | 1) {
  const to = from + delta;
  if (Math.min(from, to) <= current || Math.max(from, to) >= queue.length) return queue;
  const copy = queue.slice();
  [copy[to], copy[from]] = [copy[from], copy[to]];
  return copy;
}

// Shuffle the actual Up Next list so Next, Play next and reorder all agree.
export function shuffleUpcoming(list: Track[], current: number, random = Math.random) {
  const copy = list.slice();
  const start = current + 1;
  for (let i = copy.length - 1; i > start; i--) {
    const swap = start + Math.floor(random() * (i - start + 1));
    [copy[i], copy[swap]] = [copy[swap], copy[i]];
  }
  return copy;
}

export function restoreUpcoming(list: Track[], current: number, original: Track[]) {
  // Keep new entries at their chosen positions and never reinsert a removed song.
  const positions = new Map(original.map((song, i) => [song, i]));
  const upcoming = list.slice(current + 1);
  const sorted = upcoming.filter(song => positions.has(song))
    .sort((a, b) => positions.get(a)! - positions.get(b)!);
  let next = 0;
  return [...list.slice(0, current + 1), ...upcoming.map(song => positions.has(song) ? sorted[next++] : song)];
}
