import { Readable } from 'node:stream';
import { pipeline } from 'node:stream/promises';
import { soundCloudOriginal } from './soundcloud.mjs';

const idPattern = /^[\w-]{1,64}$/;
const playable = row => row?.type === 'song' && idPattern.test(row.id ?? '') &&
  String(row.more_info?.rights?.code) === '0' && !!row.more_info.encrypted_media_url;

function cdn(url) {
  try {
    const u = new URL(url);
    if (u.protocol === 'https:' && !u.port && !u.username && !u.password &&
        u.hostname.endsWith('.saavncdn.com')) return u.href;
  } catch { /* Missing artwork or invalid playback response. */ }
}

async function saavn(params, signal) {
  const query = new URLSearchParams({ _format: 'json', _marker: '0', ctx: 'web6dot0',
    api_version: '4', ...params });
  const response = await fetch('https://www.jiosaavn.com/api.php?' + query, {
    signal: AbortSignal.any([signal, AbortSignal.timeout(8500)]), redirect: 'error',
  });
  if (!response.ok) throw new Error('Catalog unavailable');
  return response.json();
}

export function mapSongs(rows) {
  return rows.filter(playable).map(row => {
    const info = row.more_info;
    const artists = info.artistMap?.primary_artists?.map(a => a.name).filter(Boolean);
    return {
      id: 'jiosaavn:' + row.id, title: row.title,
      artist: artists?.join(', ') || row.subtitle?.split(' - ')[0] || 'Unknown Artist',
      album: info.album || 'Single', genre: row.language || 'Music',
      cover: cdn(row.image) || '/media/north-relay.jpg',
      duration: Number(info.duration) || 0, source: 'online', formatLabel: 'JioSaavn',
      externalUrl: /^https:\/\/www\.jiosaavn\.com\/song\//.test(row.perma_url) ? row.perma_url : undefined,
      audioUrl: '/api/music/stream/' + row.id,
    };
  });
}

// Only the ID is persisted in the browser. Ask JioSaavn for a fresh signed
// playback URL on each load/seek and forward the media byte range unchanged.
async function streamSong(id, req, res, signal) {
  const range = req.headers.range;
  if (range && !/^bytes=(?:\d+-\d*|-\d+)$/.test(range)) return res.writeHead(416).end();
  const data = await saavn({ __call: 'song.getDetails', pids: id }, signal);
  const row = data.songs?.find(song => song.id === id && playable(song));
  if (!row) return res.writeHead(404).end();
  const auth = await saavn({ __call: 'song.generateAuthToken', id, bitrate: '160',
    url: row.more_info.encrypted_media_url }, signal);
  const url = auth.status === 'success' && cdn(auth.auth_url);
  if (!url) return res.writeHead(404).end();
  // Timeout only the initial response. A full song can take minutes to stream.
  const connect = new AbortController();
  const timeout = setTimeout(() => connect.abort(), 15000);
  const audio = await fetch(url, {
    redirect: 'error',
    headers: { Referer: 'https://www.jiosaavn.com/', ...(range ? { Range: range } : {}) },
    signal: AbortSignal.any([signal, connect.signal]),
  }).finally(() => clearTimeout(timeout));
  if (![200, 206].includes(audio.status) || !/^audio\//i.test(audio.headers.get('content-type'))) {
    await audio.body?.cancel();
    return res.writeHead(audio.status === 416 ? 416 : 502).end();
  }
  for (const key of ['content-type', 'content-range', 'content-length', 'accept-ranges']) {
    if (audio.headers.has(key)) res.setHeader(key, audio.headers.get(key));
  }
  res.writeHead(audio.status);
  await pipeline(Readable.fromWeb(audio.body), res);
}

// Read public search metadata only. Playback stays inside the YouTube player.
export function videoChoices(html) {
  const raw = html.split('var ytInitialData = ')[1]?.split(';</script>')[0];
  if (!raw) return [];
  const sections = JSON.parse(raw).contents?.twoColumnSearchResultsRenderer
    ?.primaryContents?.sectionListRenderer?.contents ?? [];
  return sections.flatMap(s => s.itemSectionRenderer?.contents ?? [])
    .map(item => item.videoRenderer)
    .filter(v => /^[\w-]{11}$/.test(v?.videoId ?? '') && v.title?.runs?.length)
    .slice(0, 8).map(v => ({
      id: v.videoId, title: v.title.runs.map(r => r.text).join(''),
      channel: v.ownerText?.runs?.[0]?.text, duration: v.lengthText?.simpleText,
    }));
}

export async function musicApi(req, res) {
  res.setHeader('Cache-Control', 'private, no-store');
  res.setHeader('X-Content-Type-Options', 'nosniff');
  const controller = new AbortController();
  res.on('close', () => controller.abort());
  try {
    const { pathname, searchParams } = new URL(req.url, 'http://localhost');
    if (pathname === '/soundcloud') return await soundCloudOriginal(req, res, controller.signal);
    if (req.method !== 'GET') return res.writeHead(405).end();
    const id = pathname.match(/^\/stream\/([\w-]{1,64})$/)?.[1];
    if (id) return await streamSong(id, req, res, controller.signal);
    const q = searchParams.get('q')?.trim();
    if (!q || q.length > 250) return res.writeHead(400).end();
    const signal = AbortSignal.any([controller.signal, AbortSignal.timeout(8500)]);
    let results;
    if (pathname === '/search') {
      const data = await saavn({ __call: 'search.getResults', q, n: '15', p: '1' }, signal);
      results = mapSongs(data.results ?? []);
    } else if (pathname === '/youtube') {
      const response = await fetch('https://www.youtube.com/results?' +
        new URLSearchParams({ search_query: q }), { signal, redirect: 'error' });
      if (!response.ok) throw new Error('Search unavailable');
      results = videoChoices(await response.text());
    } else {
      return res.writeHead(404).end();
    }
    res.writeHead(200, { 'Content-Type': 'application/json' }).end(JSON.stringify(results));
  } catch {
    if (!res.headersSent) res.writeHead(502).end();
    else res.destroy();
  }
}
