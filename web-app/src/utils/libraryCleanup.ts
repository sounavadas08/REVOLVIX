import type { Playlist, Track } from '../types';

const oldPlaylists = new Set([
  'pl-emerald-pulse', 'pl-after-hours', 'pl-focus-flow',
  'pl-coastline-chill', 'pl-workout-drive', 'pl-road-trip',
]);

const isSample = (id: string) => /^rx-(0[1-9]|1[0-2])$/.test(id);
const oldCover = (cover?: string) => !!cover &&
  /^\/media\/(coastline-echo|north-relay|june-avenue|mira-vale)\.jpg$/.test(cover);

export function realIds(ids: string[]) {
  return ids.filter(id => !isSample(id));
}

export function realEntries<T>(data: Record<string, T>) {
  return Object.fromEntries(Object.entries(data).filter(([id]) => !isSample(id)));
}

export function realTracks(tracks: Track[]) {
  return tracks.filter(track => !isSample(track.id)).map(track =>
    oldCover(track.cover) ? { ...track, cover: '/revolvix-planet.png' } : track);
}

export function realPlaylists(playlists: Playlist[]) {
  return playlists.flatMap(playlist => {
    const trackIds = realIds(playlist.trackIds);
    const seeded = oldPlaylists.has(playlist.id) && playlist.curated !== false;
    // A user may have added real tracks to a bundled playlist.
    if (seeded && !trackIds.length) return [];
    return [{
      ...playlist, trackIds, cover: oldCover(playlist.cover) ? undefined : playlist.cover,
      ...(seeded ? { curated: false } : {}),
    }];
  });
}
