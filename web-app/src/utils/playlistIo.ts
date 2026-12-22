import type { Playlist, SavedLyrics, Track } from '../types';

export function exportPlaylistM3u8(playlist: Playlist, tracks: Track[]): void {
  const byId = new Map(tracks.map((t) => [t.id, t]));
  const lines = ['#EXTM3U', `#PLAYLIST:${playlist.name}`];
  for (const id of playlist.trackIds) {
    const t = byId.get(id);
    if (!t) continue;
    const dur = Math.round(t.duration || 0);
    lines.push(`#EXTINF:${dur},${t.artist} - ${t.title}`);
    lines.push(t.source === 'local' ? `${t.artist} - ${t.title}.${t.formatLabel.toLowerCase()}` : t.audioUrl);
  }
  triggerDownload(
    lines.join('\n') + '\n',
    `${safeFilename(playlist.name)}.m3u8`,
    'application/vnd.apple.mpegurl'
  );
}

export function exportLyricsLrc(track: Track, lyrics: SavedLyrics): void {
  let content = lyrics.plain;
  if (lyrics.synced && lyrics.synced.length > 0) {
    content = lyrics.synced
      .map((line) => {
        const mins = Math.floor(line.time / 60).toString().padStart(2, '0');
        const secs = Math.floor(line.time % 60).toString().padStart(2, '0');
        const cs = Math.floor((line.time % 1) * 100).toString().padStart(2, '0');
        return `[${mins}:${secs}.${cs}] ${line.text}`;
      })
      .join('\n');
  }
  triggerDownload(content + '\n', `${safeFilename(`${track.artist} - ${track.title}`)}.lrc`, 'text/plain');
}

export interface ImportedM3uEntry {
  title: string;
  artist: string;
  duration: number;
  url: string;
}

export function parseM3uPlaylist(raw: string): { name: string; entries: ImportedM3uEntry[] } {
  const lines = raw.split(/\r?\n/).map((l) => l.trim()).filter(Boolean);
  let name = 'Imported Playlist';
  let pending: { title: string; artist: string; duration: number } | null = null;
  const entries: ImportedM3uEntry[] = [];

  for (const line of lines) {
    if (line.startsWith('#PLAYLIST:')) {
      name = line.slice('#PLAYLIST:'.length).trim() || name;
      continue;
    }
    if (line.startsWith('#EXTINF:')) {
      const rest = line.slice('#EXTINF:'.length);
      const comma = rest.indexOf(',');
      const dur = comma >= 0 ? Number(rest.slice(0, comma)) || 0 : 0;
      const meta = comma >= 0 ? rest.slice(comma + 1).trim() : '';
      const dash = meta.indexOf(' - ');
      if (dash >= 0) {
        pending = { artist: meta.slice(0, dash).trim(), title: meta.slice(dash + 3).trim(), duration: dur };
      } else {
        pending = { artist: 'Unknown Artist', title: meta || 'Untitled Track', duration: dur };
      }
      continue;
    }
    if (line.startsWith('#')) continue;
    entries.push({
      title: pending?.title || line.split('/').pop()?.replace(/\.[^.]+$/, '') || 'Track',
      artist: pending?.artist || 'Imported',
      duration: pending?.duration || 0,
      url: line,
    });
    pending = null;
  }
  return { name, entries };
}

export function triggerDownload(content: string, filename: string, mime: string): void {
  const blob = new Blob([content], { type: mime });
  const url = URL.createObjectURL(blob);
  const a = document.createElement('a');
  a.href = url;
  a.download = filename;
  a.click();
  URL.revokeObjectURL(url);
}

function safeFilename(raw: string): string {
  return raw.replace(/[<>:"/\\|?*]+/g, '_').trim() || 'revolvix';
}
