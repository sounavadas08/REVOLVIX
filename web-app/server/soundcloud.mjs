import { execFile } from 'node:child_process';
import { existsSync } from 'node:fs';
import { mkdtemp, rm } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { promisify } from 'node:util';

const run = promisify(execFile);
const local = fileURLToPath(new URL('../../.tooling/web-scdl/' +
  (process.platform === 'win32' ? 'Scripts/scdl.exe' : 'bin/scdl'), import.meta.url));
let busy = false;

export function trackLink(input) {
  const match = input.match(/^https:\/\/(?:www\.)?soundcloud\.com\/([\w-]{1,100})\/([\w-]{1,200})\/?(?:\?[^#\s]*)?$/);
  if (!match || /^(sets|tracks|albums|likes|reposts|popular-tracks|playlists|followers|following)$/i.test(match[2])) return;
  return 'https://soundcloud.com/' + match[1] + '/' + match[2];
}

function audioType(data) {
  const start = data.toString('ascii', 0, 4);
  if (start === 'fLaC') return 'audio/flac';
  if (start === 'OggS') return 'audio/ogg';
  if (start === 'RIFF' && data.toString('ascii', 8, 12) === 'WAVE') return 'audio/wav';
  if (data.toString('ascii', 4, 8) === 'ftyp') return 'audio/mp4';
  if (start.startsWith('ID3') || (data[0] === 255 && (data[1] & 224) === 224)) return 'audio/mpeg';
}

// Local, explicit requests only. Never read the user's scdl credentials.
export async function soundCloudOriginal(req, res, signal) {
  const host = req.headers.host;
  if (!['127.0.0.1', '::1', '::ffff:127.0.0.1'].includes(req.socket.remoteAddress) ||
      !/^(localhost|127\.0\.0\.1|\[::1\])(:\d+)?$/.test(host) ||
      req.headers.origin !== 'http://' + host || req.method !== 'POST' ||
      req.headers['content-type'] !== 'application/json') return res.writeHead(403).end();
  if (busy) return res.writeHead(429).end();
  let body = '';
  for await (const chunk of req) {
    body += chunk;
    if (body.length > 1024) return res.writeHead(413).end();
  }
  let url;
  try { url = trackLink(JSON.parse(body).url); } catch { /* Invalid payload. */ }
  if (!url) return res.writeHead(400).end();
  if (busy) return res.writeHead(429).end();
  busy = true;
  let dir;
  try {
    dir = await mkdtemp(join(tmpdir(), 'revolvix-sc-'));
    const { stdout } = await run(existsSync(local) ? local : 'scdl', [
      '-l', url, '--only-original', '--no-playlist', '--name-format', '-', '--original-metadata',
    ], {
      cwd: dir, env: { ...process.env, XDG_CONFIG_HOME: dir }, signal,
      windowsHide: true, timeout: 60000, encoding: 'buffer', maxBuffer: 64 * 1024 * 1024,
    });
    const type = audioType(stdout);
    if (!type) return res.writeHead(404).end();
    res.writeHead(200, { 'Content-Type': type }).end(stdout);
  } catch (error) {
    res.writeHead(error.code === 'ENOENT' ? 503 : 502).end();
  } finally {
    busy = false;
    if (dir) await rm(dir, { force: true, recursive: true });
  }
}
