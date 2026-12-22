const PKCE_KEY = 'revolvix.web.spotify.pkce';
const TOKEN_KEY = 'revolvix.web.spotify.token';

function randomString(length = 64): string {
  const arr = new Uint8Array(length);
  crypto.getRandomValues(arr);
  return btoa(String.fromCharCode(...arr))
    .replace(/\+/g, '-')
    .replace(/\//g, '_')
    .replace(/=+$/, '');
}

async function sha256Challenge(verifier: string): Promise<string> {
  const data = new TextEncoder().encode(verifier);
  const digest = await crypto.subtle.digest('SHA-256', data);
  return btoa(String.fromCharCode(...new Uint8Array(digest)))
    .replace(/\+/g, '-')
    .replace(/\//g, '_')
    .replace(/=+$/, '');
}

export function getDefaultSpotifyClientId(): string {
  return (import.meta.env.VITE_SPOTIFY_CLIENT_ID as string | undefined) || '';
}

export function getSavedSpotifyToken(): string | null {
  try {
    const raw = sessionStorage.getItem(TOKEN_KEY);
    if (!raw) return null;
    const parsed = JSON.parse(raw) as { token: string; expiresAt: number };
    if (Date.now() > parsed.expiresAt) {
      sessionStorage.removeItem(TOKEN_KEY);
      return null;
    }
    return parsed.token;
  } catch {
    return null;
  }
}

export function clearSpotifyToken(): void {
  sessionStorage.removeItem(TOKEN_KEY);
  sessionStorage.removeItem(PKCE_KEY);
}

export async function startSpotifyPkceLogin(clientId: string): Promise<void> {
  const cleanId = clientId.trim();
  if (!cleanId) throw new Error('Enter your Spotify app Client ID first.');
  const verifier = randomString(48);
  const state = randomString(16);
  const challenge = await sha256Challenge(verifier);
  const redirectUri = `${window.location.origin}${window.location.pathname}`;

  sessionStorage.setItem(
    PKCE_KEY,
    JSON.stringify({ verifier, state, clientId: cleanId, redirectUri })
  );

  const params = new URLSearchParams({
    client_id: cleanId,
    response_type: 'code',
    redirect_uri: redirectUri,
    state,
    scope: 'playlist-read-private playlist-read-collaborative',
    code_challenge_method: 'S256',
    code_challenge: challenge,
    show_dialog: 'true',
  });
  window.location.assign(`https://accounts.spotify.com/authorize?${params.toString()}`);
}

export async function completeSpotifyPkceIfPresent(): Promise<string | null> {
  const url = new URL(window.location.href);
  const code = url.searchParams.get('code');
  const state = url.searchParams.get('state');
  const raw = sessionStorage.getItem(PKCE_KEY);
  if (!code || !state || !raw) return null;

  const saved = JSON.parse(raw) as {
    verifier: string;
    state: string;
    clientId: string;
    redirectUri: string;
  };
  if (state !== saved.state) return null;

  // Clean URL query params immediately so refresh doesn't retry the code.
  url.searchParams.delete('code');
  url.searchParams.delete('state');
  window.history.replaceState({}, '', url.toString());
  sessionStorage.removeItem(PKCE_KEY);

  const res = await fetch('https://accounts.spotify.com/api/token', {
    method: 'POST',
    headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams({
      client_id: saved.clientId,
      grant_type: 'authorization_code',
      code,
      redirect_uri: saved.redirectUri,
      code_verifier: saved.verifier,
    }),
  });
  if (!res.ok) throw new Error('Spotify token exchange failed.');
  const json = (await res.json()) as { access_token: string; expires_in?: number };
  sessionStorage.setItem(
    TOKEN_KEY,
    JSON.stringify({
      token: json.access_token,
      expiresAt: Date.now() + (json.expires_in ?? 3600) * 1000,
    })
  );
  return json.access_token;
}

export interface SpotifyPlaylistSummary {
  id: string;
  name: string;
  description: string;
  cover?: string;
  trackCount: number;
}

export interface SpotifyTrackEntry {
  title: string;
  artist: string;
  album: string;
  durationSec: number;
  cover?: string;
}

export async function fetchSpotifyPlaylists(token: string): Promise<SpotifyPlaylistSummary[]> {
  const res = await fetch('https://api.spotify.com/v1/me/playlists?limit=50', {
    headers: { Authorization: `Bearer ${token}` },
  });
  if (!res.ok) throw new Error('Could not read Spotify playlists. Reconnect your account.');
  const json = (await res.json()) as {
    items?: Array<{
      id: string;
      name: string;
      description?: string;
      images?: Array<{ url: string }>;
      tracks?: { total?: number };
    }>;
  };
  return (json.items ?? []).map((p) => ({
    id: p.id,
    name: p.name,
    description: p.description ?? '',
    cover: p.images?.[0]?.url,
    trackCount: p.tracks?.total ?? 0,
  }));
}

export async function fetchSpotifyPlaylistTracks(
  token: string,
  playlistId: string
): Promise<SpotifyTrackEntry[]> {
  const out: SpotifyTrackEntry[] = [];
  let url: string | null =
    `https://api.spotify.com/v1/playlists/${encodeURIComponent(playlistId)}/tracks?limit=100`;
  while (url && out.length < 300) {
    const res = await fetch(url, { headers: { Authorization: `Bearer ${token}` } });
    if (!res.ok) break;
    const json = (await res.json()) as {
      next?: string | null;
      items?: Array<{
        track?: {
          name?: string;
          duration_ms?: number;
          artists?: Array<{ name?: string }>;
          album?: { name?: string; images?: Array<{ url: string }> };
        } | null;
      }>;
    };
    for (const item of json.items ?? []) {
      const t = item.track;
      if (!t?.name) continue;
      out.push({
        title: t.name,
        artist: (t.artists ?? []).map((a) => a.name).filter(Boolean).join(', ') || 'Unknown',
        album: t.album?.name ?? 'Single',
        durationSec: Math.round((t.duration_ms ?? 0) / 1000),
        cover: t.album?.images?.[0]?.url,
      });
    }
    url = json.next ?? null;
  }
  return out;
}
