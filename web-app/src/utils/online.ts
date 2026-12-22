import type { LyricLine, SavedLyrics, Track } from '../types';

const AUDIUS_APP = 'REVOLVIX';
const ARCHIVE_FORMAT_PRIORITY: Record<string, number> = {
  flac: 100,
  wav: 90,
  m4a: 80,
  aac: 75,
  mp3: 70,
  opus: 65,
  ogg: 60,
};

interface AudiusRawTrack {
  id?: string | number;
  title?: string;
  duration?: number;
  genre?: string;
  permalink?: string;
  artwork?: Record<string, string>;
  user?: { name?: string; handle?: string };
  stream?: { url?: string };
  access?: { stream?: boolean };
  is_streamable?: boolean;
  is_available?: boolean;
  is_stream_gated?: boolean;
}

function mapAudiusTrack(item: AudiusRawTrack): Track | null {
  const id = item.id != null ? String(item.id) : '';
  const title = item.title?.trim() ?? '';
  if (!id || !title) return null;
  if (item.is_streamable === false || item.is_available === false || item.is_stream_gated === true) {
    return null;
  }
  if (item.access && item.access.stream === false) return null;

  const directStream = item.stream?.url;
  const audioUrl =
    directStream && directStream.startsWith('https://')
      ? directStream
      : `https://api.audius.co/v1/tracks/${encodeURIComponent(id)}/stream?app_name=${AUDIUS_APP}`;

  const cover =
    item.artwork?.['480x480'] ||
    item.artwork?.['150x150'] ||
    '/media/north-relay.jpg';

  return {
    id: `audius:${id}`,
    title,
    artist: item.user?.name?.trim() || item.user?.handle || 'Audius Artist',
    album: item.genre || 'Audius',
    genre: item.genre || 'Online',
    cover,
    duration: typeof item.duration === 'number' && item.duration > 0 ? item.duration : 180,
    audioUrl,
    source: 'online',
    formatLabel: 'Audius 320k',
    externalUrl: item.permalink ? `https://audius.co${item.permalink}` : undefined,
  };
}

export async function searchAudiusTracks(
  query: string,
  limit = 15,
  signal?: AbortSignal
): Promise<Track[]> {
  const q = query.trim();
  if (!q) return [];
  try {
    const res = await fetch(
      `https://api.audius.co/v1/tracks/search?query=${encodeURIComponent(q)}&app_name=${AUDIUS_APP}&limit=${limit}`,
      { signal }
    );
    if (!res.ok) return [];
    const json = (await res.json()) as { data?: AudiusRawTrack[] };
    return (json.data ?? []).map(mapAudiusTrack).filter((t): t is Track => Boolean(t));
  } catch {
    return [];
  }
}

export async function fetchAudiusTrending(limit = 12, signal?: AbortSignal): Promise<Track[]> {
  try {
    const res = await fetch(
      `https://api.audius.co/v1/tracks/trending?app_name=${AUDIUS_APP}&limit=${limit}`,
      { signal }
    );
    if (!res.ok) return [];
    const json = (await res.json()) as { data?: AudiusRawTrack[] };
    return (json.data ?? []).map(mapAudiusTrack).filter((t): t is Track => Boolean(t));
  } catch {
    return [];
  }
}

export async function fetchAudiusRelated(audiusId: string, limit = 10): Promise<Track[]> {
  try {
    const res = await fetch(
      `https://api.audius.co/v1/tracks/${encodeURIComponent(audiusId)}/related?app_name=${AUDIUS_APP}&limit=${limit}`
    );
    if (!res.ok) return [];
    const json = (await res.json()) as { data?: AudiusRawTrack[] };
    return (json.data ?? []).map(mapAudiusTrack).filter((t): t is Track => Boolean(t));
  } catch {
    return [];
  }
}

export async function searchItunesPreviews(
  query: string,
  limit = 12,
  signal?: AbortSignal
): Promise<Track[]> {
  const q = query.trim();
  if (!q) return [];
  try {
    const res = await fetch(
      `https://itunes.apple.com/search?media=music&entity=song&limit=${limit}&term=${encodeURIComponent(q)}`,
      { signal }
    );
    if (!res.ok) return [];
    const json = (await res.json()) as {
      results?: Array<{
        trackId: number;
        trackName: string;
        artistName: string;
        collectionName?: string;
        primaryGenreName?: string;
        artworkUrl100?: string;
        previewUrl?: string;
        trackViewUrl?: string;
      }>;
    };
    const out: Track[] = [];
    for (const item of json.results ?? []) {
      if (!item.previewUrl) continue;
      out.push({
        id: `itunes:${item.trackId}`,
        title: item.trackName,
        artist: item.artistName,
        album: item.collectionName || 'Single',
        genre: item.primaryGenreName || 'Pop',
        cover: (item.artworkUrl100 || '/media/coastline-echo.jpg').replace('100x100', '400x400'),
        duration: 30,
        audioUrl: item.previewUrl,
        source: 'online',
        formatLabel: 'iTunes 30s Preview',
        externalUrl: item.trackViewUrl,
      });
    }
    return out;
  } catch {
    return [];
  }
}

function readArchiveText(value: unknown): string {
  if (typeof value === 'string') return value.trim();
  if (Array.isArray(value)) return value.map((v) => String(v)).join(', ').trim();
  return '';
}

function bestArchiveFormat(raw: unknown): { label: string; ext: string } | null {
  const list = Array.isArray(raw) ? raw : raw ? [raw] : [];
  let best: { score: number; label: string; ext: string } | null = null;
  for (const item of list) {
    const lower = String(item).toLowerCase();
    for (const [ext, score] of Object.entries(ARCHIVE_FORMAT_PRIORITY)) {
      if (lower.includes(ext)) {
        if (!best || score > best.score) {
          best = { score, label: ext.toUpperCase(), ext };
        }
      }
    }
  }
  return best ? { label: best.label, ext: best.ext } : null;
}

export async function searchInternetArchive(
  query: string,
  limit = 10,
  signal?: AbortSignal
): Promise<Track[]> {
  const sanitized = query
    .replace(/["\\():]/g, ' ')
    .trim()
    .split(/\s+/)
    .filter(Boolean)
    .join(' AND ');
  if (!sanitized) return [];
  const lucene = `mediatype:audio AND (${sanitized}) AND -access-restricted-item:true`;
  const params = new URLSearchParams({
    q: lucene,
    rows: String(Math.min(20, Math.max(1, limit))),
    output: 'json',
  });
  for (const f of ['identifier', 'title', 'creator', 'format']) params.append('fl[]', f);

  try {
    const res = await fetch(`https://archive.org/advancedsearch.php?${params.toString()}`, {
      signal,
    });
    if (!res.ok) return [];
    const json = (await res.json()) as {
      response?: {
        docs?: Array<{
          identifier?: string;
          title?: unknown;
          creator?: unknown;
          format?: unknown;
        }>;
      };
    };
    const out: Track[] = [];
    for (const doc of json.response?.docs ?? []) {
      const id = doc.identifier?.trim();
      const title = readArchiveText(doc.title);
      if (!id || !title) continue;
      const fmt = bestArchiveFormat(doc.format);
      if (!fmt) continue;
      out.push({
        id: `archive:${id}`,
        title,
        artist: readArchiveText(doc.creator) || 'Internet Archive',
        album: 'Internet Archive',
        genre: 'Open Audio',
        cover: `https://archive.org/services/img/${encodeURIComponent(id)}`,
        duration: 0,
        audioUrl: '',
        source: 'archive',
        archiveIdentifier: id,
        formatLabel: `Archive ${fmt.label}`,
        downloadable: true,
        externalUrl: `https://archive.org/details/${encodeURIComponent(id)}`,
      });
    }
    return out;
  } catch {
    return [];
  }
}

export async function resolveInternetArchiveStream(
  identifier: string
): Promise<{ audioUrl: string; formatLabel: string; duration: number } | null> {
  try {
    const res = await fetch(`https://archive.org/metadata/${encodeURIComponent(identifier)}`);
    if (!res.ok) return null;
    const json = (await res.json()) as {
      files?: Array<{ name?: string; length?: string | number; format?: string }>;
    };
    let best: { name: string; score: number; ext: string; duration: number } | null = null;
    for (const file of json.files ?? []) {
      const name = file.name ?? '';
      if (!name || name.startsWith('_')) continue;
      const ext = name.split('.').pop()?.toLowerCase() ?? '';
      const score = ARCHIVE_FORMAT_PRIORITY[ext];
      if (!score) continue;
      const rawLen = typeof file.length === 'number' ? file.length : Number(file.length);
      const duration = Number.isFinite(rawLen) && rawLen > 0 ? rawLen : 0;
      if (!best || score > best.score) {
        best = { name, score, ext, duration };
      }
    }
    if (!best) return null;
    const encodedPath = best.name
      .split('/')
      .map((seg) => encodeURIComponent(seg))
      .join('/');
    return {
      audioUrl: `https://archive.org/download/${encodeURIComponent(identifier)}/${encodedPath}`,
      formatLabel: `Archive ${best.ext.toUpperCase()}`,
      duration: best.duration,
    };
  } catch {
    return null;
  }
}

export async function searchMusicBrainz(
  query: string,
  limit = 12,
  signal?: AbortSignal
): Promise<Track[]> {
  const q = query.trim();
  if (!q) return [];
  try {
    const res = await fetch(
      `https://musicbrainz.org/ws/2/recording/?query=${encodeURIComponent(q)}&fmt=json&limit=${Math.min(
        25,
        Math.max(1, limit)
      )}`,
      {
        signal,
        headers: { Accept: 'application/json' },
      }
    );
    if (!res.ok) return [];
    const json = (await res.json()) as {
      recordings?: Array<{
        id?: string;
        title?: string;
        length?: number;
        'artist-credit'?: Array<{ name?: string; joinphrase?: string }>;
        releases?: Array<{ id?: string; title?: string }>;
      }>;
    };
    const out: Track[] = [];
    for (const raw of json.recordings ?? []) {
      if (!raw.id || !raw.title) continue;
      const artist = (raw['artist-credit'] ?? [])
        .map((c) => `${c.name ?? ''}${c.joinphrase ?? ''}`)
        .join('')
        .trim();
      const release = raw.releases?.[0];
      out.push({
        id: `mb:${raw.id}`,
        title: raw.title,
        artist: artist || 'Unknown Artist',
        album: release?.title || 'Single',
        genre: 'Catalog',
        cover: release?.id
          ? `https://coverartarchive.org/release/${release.id}/front-250`
          : '/media/coastline-echo.jpg',
        duration: typeof raw.length === 'number' && raw.length > 0 ? raw.length / 1000 : 0,
        audioUrl: '',
        source: 'musicbrainz',
        metadataOnly: true,
        formatLabel: 'Metadata Only',
        externalUrl: `https://musicbrainz.org/recording/${raw.id}`,
      });
    }
    return out;
  } catch {
    return [];
  }
}

export async function searchJioSaavn(query: string, signal?: AbortSignal): Promise<Track[]> {
  if (!query.trim()) return [];
  const response = await fetch('/api/music/search?q=' + encodeURIComponent(query.trim()), { signal });
  if (!response.ok) throw new Error('JioSaavn unavailable');
  const rows: Track[] = await response.json();
  const entities = document.createElement('textarea');
  function decode(value: string) {
    entities.innerHTML = value.replaceAll('<', '&lt;');
    return entities.value;
  }
  return rows.map(row => ({
    ...row, title: decode(row.title), artist: decode(row.artist), album: decode(row.album),
  }));
}

export function parseLrc(raw: string): LyricLine[] {
  const lines: LyricLine[] = [];
  let offsetMs = 0;
  const tagRegex = /\[(\d{1,3}):(\d{2})(?:[.:](\d{1,3}))?\]/g;
  const offsetRegex = /^\[offset:([+-]?\d+)\]$/i;
  const metaRegex = /^\[[a-zA-Z]+:.*\]$/;

  for (const rawRow of raw.replace(/\r\n/g, '\n').split('\n')) {
    const row = rawRow.trim();
    if (!row) continue;
    const offMatch = offsetRegex.exec(row);
    if (offMatch) {
      offsetMs = Number(offMatch[1]) || 0;
      continue;
    }
    const matches = Array.from(row.matchAll(tagRegex));
    if (matches.length > 0) {
      const text = row.replace(tagRegex, '').trim() || '♪';
      for (const m of matches) {
        const mins = Number(m[1]);
        const secs = Number(m[2]);
        const frac = m[3] ? Number(m[3].padEnd(3, '0')) : 0;
        const ms = Math.max(0, (mins * 60 + secs) * 1000 + frac - offsetMs);
        lines.push({ time: ms / 1000, text });
      }
      continue;
    }
    if (metaRegex.test(row)) continue;
  }
  return lines.sort((a, b) => a.time - b.time);
}

export async function fetchLyrics(track: Track): Promise<SavedLyrics | null> {
  // 1) Exact /api/get lookup
  try {
    const url = `https://lrclib.net/api/get?track_name=${encodeURIComponent(
      track.title
    )}&artist_name=${encodeURIComponent(track.artist)}`;
    const res = await fetch(url);
    if (res.ok) {
      const data = (await res.json()) as {
        syncedLyrics?: string | null;
        plainLyrics?: string | null;
      };
      if (data.syncedLyrics) {
        return {
          plain: data.plainLyrics || data.syncedLyrics,
          synced: parseLrc(data.syncedLyrics),
          source: 'LRCLIB Synced',
        };
      }
      if (data.plainLyrics) {
        return { plain: data.plainLyrics, source: 'LRCLIB' };
      }
    }
  } catch {
    // Fall through to search endpoint.
  }

  // 2) Fuzzy /api/search fallback
  try {
    const q = `${track.title} ${track.artist}`.trim();
    const res = await fetch(`https://lrclib.net/api/search?q=${encodeURIComponent(q)}`);
    if (!res.ok) return null;
    const rows = (await res.json()) as Array<{
      syncedLyrics?: string | null;
      plainLyrics?: string | null;
    }>;
    const best =
      rows.find((r) => r.syncedLyrics) ?? rows.find((r) => r.plainLyrics) ?? null;
    if (!best) return null;
    if (best.syncedLyrics) {
      return {
        plain: best.plainLyrics || best.syncedLyrics,
        synced: parseLrc(best.syncedLyrics),
        source: 'LRCLIB Search (Synced)',
      };
    }
    if (best.plainLyrics) {
      return { plain: best.plainLyrics, source: 'LRCLIB Search' };
    }
    return null;
  } catch {
    return null;
  }
}
