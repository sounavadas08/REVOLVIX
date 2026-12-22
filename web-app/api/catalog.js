import { musicApi } from '../server/music.mjs';

// Vite removes the mount point before calling musicApi. Recreate that
// request on Vercel while preserving the search parameters and Range header.
export default function catalog(req, res) {
  if (req.method !== 'GET') return res.writeHead(405, { Allow: 'GET' }).end();
  const url = new URL(req.url, 'http://localhost');
  const prefix = '/api/music/';
  const path = url.pathname.startsWith(prefix)
    ? url.pathname.slice(prefix.length)
    : url.searchParams.get('musicPath') ?? req.query?.musicPath;
  // The SoundCloud helper launches a local executable and stays local-only.
  if (typeof path !== 'string' || !/^[\w-]+(?:\/[\w-]+)?$/.test(path) || path === 'soundcloud') {
    return res.writeHead(404).end();
  }
  url.searchParams.delete('musicPath');
  req.url = '/' + path + url.search;
  return musicApi(req, res);
}
