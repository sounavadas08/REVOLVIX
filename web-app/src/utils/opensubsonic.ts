import type { OpenSubsonicConfig, Playlist, Track } from '../types';

/** Compact pure-TS MD5 (RFC 1321) for OpenSubsonic salted token auth (`t = md5(password + salt)`). */
function md5Hex(input: string): string {
  const bytes = new TextEncoder().encode(input);
  const len = bytes.length;
  const wordCount = (((len + 8) >> 6) + 1) << 4;
  const words = new Int32Array(wordCount);
  for (let i = 0; i < len; i++) {
    words[i >> 2] |= bytes[i] << ((i % 4) << 3);
  }
  words[len >> 2] |= 0x80 << ((len % 4) << 3);
  words[wordCount - 2] = len << 3;

  const s = [
    7, 12, 17, 22, 7, 12, 17, 22, 7, 12, 17, 22, 7, 12, 17, 22,
    5, 9, 14, 20, 5, 9, 14, 20, 5, 9, 14, 20, 5, 9, 14, 20,
    4, 11, 16, 23, 4, 11, 16, 23, 4, 11, 16, 23, 4, 11, 16, 23,
    6, 10, 15, 21, 6, 10, 15, 21, 6, 10, 15, 21, 6, 10, 15, 21,
  ];
  const k = new Int32Array(64);
  for (let i = 0; i < 64; i++) {
    k[i] = Math.floor(Math.abs(Math.sin(i + 1)) * 0x100000000) | 0;
  }

  let a0 = 0x67452301;
  let b0 = 0xefcdab89 | 0;
  let c0 = 0x98badcfe | 0;
  let d0 = 0x10325476;

  for (let i = 0; i < wordCount; i += 16) {
    let a = a0;
    let b = b0;
    let c = c0;
    let d = d0;
    for (let j = 0; j < 64; j++) {
      let f = 0;
      let g = 0;
      if (j < 16) {
        f = (b & c) | (~b & d);
        g = j;
      } else if (j < 32) {
        f = (d & b) | (~d & c);
        g = (5 * j + 1) % 16;
      } else if (j < 48) {
        f = b ^ c ^ d;
        g = (3 * j + 5) % 16;
      } else {
        f = c ^ (b | ~d);
        g = (7 * j) % 16;
      }
      const temp = d;
      d = c;
      c = b;
      const sum = (a + f + k[j] + words[i + g]) | 0;
      const shift = s[j];
      b = (b + ((sum << shift) | (sum >>> (32 - shift)))) | 0;
      a = temp;
    }
    a0 = (a0 + a) | 0;
    b0 = (b0 + b) | 0;
    c0 = (c0 + c) | 0;
    d0 = (d0 + d) | 0;
  }

  return [a0, b0, c0, d0]
    .map((w) => {
      let out = '';
      for (let b = 0; b < 4; b++) {
        out += ((w >>> (b * 8)) & 0xff).toString(16).padStart(2, '0');
      }
      return out;
    })
    .join('');
}

export function validateOpenSubsonicConfig(cfg: OpenSubsonicConfig): OpenSubsonicConfig {
  let url: URL;
  try {
    url = new URL(cfg.origin.trim());
  } catch {
    throw new Error('Enter a valid server URL.');
  }
  const loopback =
    url.hostname === '127.0.0.1' || url.hostname === 'localhost' || url.hostname === '::1';
  if (url.protocol !== 'https:' && !(loopback && url.protocol === 'http:')) {
    throw new Error('Remote OpenSubsonic servers must use HTTPS.');
  }
  if (!cfg.useApiKey && !cfg.username.trim()) {
    throw new Error('Enter your server username.');
  }
  if (!cfg.secret) {
    throw new Error(cfg.useApiKey ? 'Enter your API key.' : 'Enter your password.');
  }
  const cleanOrigin = `${url.origin}${url.pathname.replace(/\/+$/, '')}`;
  return {
    origin: cleanOrigin,
    username: cfg.username.trim(),
    secret: cfg.secret,
    useApiKey: cfg.useApiKey,
  };
}

function buildParams(cfg: OpenSubsonicConfig, extra: Record<string, string> = {}): URLSearchParams {
  const p = new URLSearchParams({
    v: '1.16.1',
    c: 'REVOLVIX',
    f: 'json',
    ...extra,
  });
  if (cfg.useApiKey) {
    p.set('apiKey', cfg.secret);
  } else {
    const salt = Math.random().toString(36).slice(2, 12);
    p.set('u', cfg.username);
    p.set('s', salt);
    p.set('t', md5Hex(cfg.secret + salt));
  }
  return p;
}

interface SubsonicSong {
  id?: string;
  title?: string;
  artist?: string;
  album?: string;
  genre?: string;
  coverArt?: string;
  duration?: number;
  suffix?: string;
  bitRate?: number;
}

function mapSong(cfg: OpenSubsonicConfig, s: SubsonicSong): Track | null {
  if (!s.id || !s.title) return null;
  const coverUrl = s.coverArt
    ? `${cfg.origin}/rest/getCoverArt.view?${buildParams(cfg, { id: s.coverArt, size: '400' }).toString()}`
    : '/media/north-relay.jpg';
  const streamUrl = `${cfg.origin}/rest/stream.view?${buildParams(cfg, { id: s.id }).toString()}`;
  const fmt = (s.suffix || 'STREAM').toUpperCase();
  return {
    id: `subsonic:${s.id}`,
    title: s.title,
    artist: s.artist || 'Server Artist',
    album: s.album || 'Media Server',
    genre: s.genre || 'Server',
    cover: coverUrl,
    duration: typeof s.duration === 'number' ? s.duration : 0,
    audioUrl: streamUrl,
    source: 'server',
    formatLabel: s.bitRate ? `${fmt} ${s.bitRate}k` : fmt,
    downloadable: true,
  };
}

async function subsonicGet(
  cfg: OpenSubsonicConfig,
  endpoint: string,
  extra: Record<string, string> = {},
  signal?: AbortSignal
): Promise<Record<string, unknown>> {
  const url = `${cfg.origin}/rest/${endpoint}.view?${buildParams(cfg, extra).toString()}`;
  const res = await fetch(url, { signal });
  if (!res.ok) throw new Error(`Server returned HTTP ${res.status}.`);
  const json = (await res.json()) as { 'subsonic-response'?: Record<string, unknown> };
  const body = json['subsonic-response'];
  if (!body || body.status !== 'ok') {
    const err = body?.error as { message?: string } | undefined;
    throw new Error(err?.message || 'OpenSubsonic server rejected the request.');
  }
  return body;
}

export async function testOpenSubsonic(cfg: OpenSubsonicConfig): Promise<string> {
  const valid = validateOpenSubsonicConfig(cfg);
  const res = await subsonicGet(valid, 'ping');
  return String(res.serverVersion ?? res.version ?? 'Connected');
}

export async function searchOpenSubsonic(
  cfg: OpenSubsonicConfig,
  query: string,
  limit = 20,
  signal?: AbortSignal
): Promise<Track[]> {
  const q = query.trim();
  if (!q) return [];
  const res = await subsonicGet(
    cfg,
    'search3',
    { query: q, songCount: String(limit), albumCount: '0', artistCount: '0' },
    signal
  );
  const searchResult = res.searchResult3 as { song?: SubsonicSong[] } | undefined;
  return (searchResult?.song ?? [])
    .map((s) => mapSong(cfg, s))
    .filter((t): t is Track => Boolean(t));
}

export async function fetchOpenSubsonicPlaylists(
  cfg: OpenSubsonicConfig
): Promise<{ playlists: Playlist[]; tracks: Track[] }> {
  const res = await subsonicGet(cfg, 'getPlaylists');
  const rawList = ((res.playlists as { playlist?: Array<{ id?: string; name?: string; comment?: string }> })?.playlist ?? []);
  const tracksById = new Map<string, Track>();
  const playlists: Playlist[] = [];

  for (const pl of rawList.slice(0, 12)) {
    if (!pl.id || !pl.name) continue;
    try {
      const detail = await subsonicGet(cfg, 'getPlaylist', { id: pl.id });
      const entries = ((detail.playlist as { entry?: SubsonicSong[] })?.entry ?? []);
      const ids: string[] = [];
      for (const e of entries) {
        const mapped = mapSong(cfg, e);
        if (!mapped) continue;
        tracksById.set(mapped.id, mapped);
        ids.push(mapped.id);
      }
      playlists.push({
        id: `subsonic-pl:${pl.id}`,
        name: pl.name,
        description: pl.comment || 'Synced from OpenSubsonic server',
        cover: ids.length > 0 ? tracksById.get(ids[0])?.cover : '/media/north-relay.jpg',
        trackIds: ids,
        createdAt: Date.now(),
        source: 'server',
      });
    } catch {
      // Skip unreadable playlist.
    }
  }
  return { playlists, tracks: Array.from(tracksById.values()) };
}
