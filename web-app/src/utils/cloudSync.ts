import type {
  CloudConfig,
  CloudDevice,
  CloudSession,
  PlaybackCheckpoint,
  RemotePlaybackDevice,
} from '../types';

export function getDefaultCloudConfig(): CloudConfig | null {
  const envUrl = import.meta.env.VITE_SUPABASE_URL as string | undefined;
  const envKey = import.meta.env.VITE_SUPABASE_PUBLISHABLE_KEY as string | undefined;
  // Browser-safe project defaults for the first-party Vercel build. A
  // self-hosted build can override the pair together using Vite variables.
  if (!envUrl && !envKey) {
    return validateCloudConfig({
      origin: 'https://chknhzxjtacizueglmvk.supabase.co',
      publishableKey: 'sb_publishable_VeHdKtAlhAzHiX-113oESg_i6eu2vaX',
    });
  }
  if (envUrl && envKey) {
    try {
      return validateCloudConfig({ origin: envUrl, publishableKey: envKey });
    } catch {
      return null;
    }
  }
  return null;
}

export function validateCloudConfig(cfg: CloudConfig): CloudConfig {
  let uri: URL;
  try {
    uri = new URL(cfg.origin.trim());
  } catch {
    throw new Error('Enter a valid HTTPS Supabase project URL.');
  }
  if (uri.protocol !== 'https:' || uri.search || uri.hash) {
    throw new Error('Supabase URL must be an HTTPS origin (no query or hash).');
  }
  const key = cfg.publishableKey.trim();
  if (!/^sb_publishable_[A-Za-z0-9_-]+$/.test(key)) {
    throw new Error('Enter the public sb_publishable_… key (never a secret/service role key).');
  }
  return { origin: uri.origin, publishableKey: key };
}

export function getOrCreateDeviceId(): string {
  const key = 'revolvix.web.deviceId';
  try {
    const existing = localStorage.getItem(key);
    if (existing && /^[0-9a-f-]{36}$/i.test(existing)) return existing;
    const id = crypto.randomUUID();
    localStorage.setItem(key, id);
    return id;
  } catch {
    return crypto.randomUUID();
  }
}

function authHeaders(cfg: CloudConfig, token?: string): HeadersInit {
  const h: Record<string, string> = {
    apikey: cfg.publishableKey,
    Accept: 'application/json',
    'Content-Type': 'application/json',
  };
  if (token) h.Authorization = `Bearer ${token}`;
  return h;
}

function mapSession(raw: Record<string, unknown>): CloudSession {
  const user = (raw.user as Record<string, unknown>) ?? {};
  const meta = (user.user_metadata as Record<string, unknown>) ?? {};
  const expiresIn = typeof raw.expires_in === 'number' ? raw.expires_in : 3600;
  return {
    accessToken: String(raw.access_token ?? ''),
    refreshToken: String(raw.refresh_token ?? ''),
    expiresAt: Date.now() + expiresIn * 1000,
    userId: String(user.id ?? ''),
    email: String(user.email ?? ''),
    displayName: typeof meta.display_name === 'string' ? meta.display_name : undefined,
    avatarUrl: typeof meta.avatar_url === 'string' ? meta.avatar_url : undefined,
  };
}

export async function cloudSignIn(
  cfg: CloudConfig,
  email: string,
  password: string
): Promise<CloudSession> {
  const res = await fetch(`${cfg.origin}/auth/v1/token?grant_type=password`, {
    method: 'POST',
    headers: authHeaders(cfg),
    body: JSON.stringify({ email: email.trim(), password }),
  });
  const body = (await res.json()) as Record<string, unknown>;
  if (!res.ok) {
    throw new Error(String(body.msg ?? body.error_description ?? 'Sign in failed.'));
  }
  return mapSession(body);
}

export async function cloudSignUp(
  cfg: CloudConfig,
  email: string,
  password: string
): Promise<{ session: CloudSession | null; needsConfirmation: boolean }> {
  const res = await fetch(`${cfg.origin}/auth/v1/signup`, {
    method: 'POST',
    headers: authHeaders(cfg),
    body: JSON.stringify({ email: email.trim(), password }),
  });
  const body = (await res.json()) as Record<string, unknown>;
  if (!res.ok) {
    throw new Error(String(body.msg ?? body.error_description ?? 'Sign up failed.'));
  }
  if (body.access_token) {
    return { session: mapSession(body), needsConfirmation: false };
  }
  return { session: null, needsConfirmation: true };
}

export async function cloudVerifyOtp(
  cfg: CloudConfig,
  email: string,
  token: string,
  type: 'signup' | 'recovery' = 'signup'
): Promise<CloudSession> {
  const res = await fetch(`${cfg.origin}/auth/v1/verify`, {
    method: 'POST',
    headers: authHeaders(cfg),
    body: JSON.stringify({ email: email.trim(), token: token.trim(), type }),
  });
  const body = (await res.json()) as Record<string, unknown>;
  if (!res.ok) {
    throw new Error(String(body.msg ?? body.error_description ?? 'Verification failed.'));
  }
  return mapSession(body);
}

export function parseAuthVerificationInput(raw: string): {
  otp: string | null;
  code: string | null;
  accessToken: string | null;
} {
  const value = raw.trim();
  if (/^\d{6,10}$/.test(value)) {
    return { otp: value, code: null, accessToken: null };
  }
  try {
    const uri = new URL(value);
    const code = uri.searchParams.get('code');
    if (code) return { otp: null, code, accessToken: null };
    const hashParams = new URLSearchParams(uri.hash.replace(/^#/, ''));
    const accessToken = hashParams.get('access_token');
    if (accessToken) return { otp: null, code: null, accessToken };
  } catch {
    // Not a URL; check UUID code below.
  }
  if (/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(value)) {
    return { otp: null, code: value, accessToken: null };
  }
  return { otp: null, code: null, accessToken: null };
}

export async function cloudResendConfirmation(cfg: CloudConfig, email: string): Promise<void> {
  const res = await fetch(`${cfg.origin}/auth/v1/resend`, {
    method: 'POST',
    headers: authHeaders(cfg),
    body: JSON.stringify({ type: 'signup', email: email.trim() }),
  });
  if (!res.ok) {
    const body = (await res.json().catch(() => ({}))) as Record<string, unknown>;
    throw new Error(String(body.msg ?? body.error_description ?? 'Could not resend confirmation email.'));
  }
}

export async function cloudUpdatePassword(
  cfg: CloudConfig,
  accessToken: string,
  newPassword: string
): Promise<void> {
  const res = await fetch(`${cfg.origin}/auth/v1/user`, {
    method: 'PUT',
    headers: authHeaders(cfg, accessToken),
    body: JSON.stringify({ password: newPassword }),
  });
  if (!res.ok) {
    const body = (await res.json().catch(() => ({}))) as Record<string, unknown>;
    throw new Error(String(body.msg ?? body.error_description ?? 'Could not update password.'));
  }
}

export async function cloudSendPasswordReset(cfg: CloudConfig, email: string): Promise<void> {
  const res = await fetch(`${cfg.origin}/auth/v1/recover`, {
    method: 'POST',
    headers: authHeaders(cfg),
    body: JSON.stringify({ email: email.trim() }),
  });
  if (!res.ok) {
    const body = (await res.json().catch(() => ({}))) as Record<string, unknown>;
    throw new Error(String(body.msg ?? body.error_description ?? 'Could not send reset email.'));
  }
}

export async function cloudRefreshSession(
  cfg: CloudConfig,
  refreshToken: string
): Promise<CloudSession> {
  const res = await fetch(`${cfg.origin}/auth/v1/token?grant_type=refresh_token`, {
    method: 'POST',
    headers: authHeaders(cfg),
    body: JSON.stringify({ refresh_token: refreshToken }),
  });
  const body = (await res.json()) as Record<string, unknown>;
  if (!res.ok) {
    throw new Error('Session expired. Please sign in again.');
  }
  return mapSession(body);
}

export async function cloudSignOut(cfg: CloudConfig, token: string): Promise<void> {
  await fetch(`${cfg.origin}/auth/v1/logout?scope=local`, {
    method: 'POST',
    headers: authHeaders(cfg, token),
  }).catch(() => {});
}

async function rpc<T>(
  cfg: CloudConfig,
  token: string,
  fnName: string,
  payload: Record<string, unknown>
): Promise<T> {
  const res = await fetch(`${cfg.origin}/rest/v1/rpc/${fnName}`, {
    method: 'POST',
    headers: authHeaders(cfg, token),
    body: JSON.stringify(payload),
  });
  const text = await res.text();
  const body = text ? (JSON.parse(text) as unknown) : null;
  if (!res.ok) {
    const msg =
      body && typeof body === 'object' && 'message' in body
        ? String((body as { message?: unknown }).message)
        : `Sync error (${res.status})`;
    throw new Error(msg);
  }
  return body as T;
}

export async function cloudRegisterDevice(
  cfg: CloudConfig,
  token: string,
  deviceId: string
): Promise<void> {
  // Existing Supabase schema allows ('android', 'windows'); register Web as 'windows'
  // with an unmistakable label so cross-device sync works without altering hosted SQL.
  await rpc(cfg, token, 'revolvix_sync_register_device', {
    p_device_id: deviceId,
    p_label: 'Web Browser (REVOLVIX)',
    p_platform: 'windows',
  });
}

export interface SyncChangeRow {
  kind: 'favorite' | 'resume';
  entity_key: string;
  revision: number;
  data: Record<string, unknown>;
}

export async function cloudPullChanges(
  cfg: CloudConfig,
  token: string,
  deviceId: string,
  after = 0
): Promise<{ cursor: number; hasMore: boolean; changes: SyncChangeRow[] }> {
  const res = await rpc<{
    cursor: number;
    has_more: boolean;
    changes: SyncChangeRow[];
  }>(cfg, token, 'revolvix_sync_pull', {
    p_device_id: deviceId,
    p_after: after,
    p_limit: 100,
  });
  return {
    cursor: res.cursor ?? after,
    hasMore: Boolean(res.has_more),
    changes: res.changes ?? [],
  };
}

export async function cloudApplyFavorite(
  cfg: CloudConfig,
  token: string,
  deviceId: string,
  track: { sha256: string; title: string; artist: string; album: string; durationSec: number },
  liked: boolean,
  baseRevision = 0
): Promise<{ applied: boolean; revision: number | null }> {
  const res = await rpc<{ status: string; revision?: number }>(
    cfg,
    token,
    'revolvix_sync_apply',
    {
      p_device_id: deviceId,
      p_mutation_id: crypto.randomUUID(),
      p_kind: 'favorite',
      p_base_revision: baseRevision,
      p_data: {
        track_key: track.sha256,
        title: track.title.slice(0, 512) || 'Untitled',
        artist: track.artist.slice(0, 512),
        album: track.album.slice(0, 512),
        duration_ms: Math.max(0, Math.round(track.durationSec * 1000)),
        liked,
      },
    }
  );
  return {
    applied: res.status === 'applied',
    revision: typeof res.revision === 'number' ? res.revision : null,
  };
}

export async function cloudApplyResume(
  cfg: CloudConfig,
  token: string,
  deviceId: string,
  checkpoint: PlaybackCheckpoint & { album?: string },
  baseRevision = 0
): Promise<{ applied: boolean; revision: number | null }> {
  if (!checkpoint.sha256) return { applied: false, revision: null };
  const res = await rpc<{ status: string; revision?: number }>(
    cfg,
    token,
    'revolvix_sync_apply',
    {
      p_device_id: deviceId,
      p_mutation_id: crypto.randomUUID(),
      p_kind: 'resume',
      p_base_revision: baseRevision,
      p_data: {
        track_key: checkpoint.sha256,
        title: checkpoint.title.slice(0, 512) || 'Untitled',
        artist: checkpoint.artist.slice(0, 512),
        album: (checkpoint.album ?? '').slice(0, 512),
        duration_ms: Math.max(0, Math.round(checkpoint.durationSec * 1000)),
        position_ms: Math.max(0, Math.round(checkpoint.positionSec * 1000)),
      },
    }
  );
  return {
    applied: res.status === 'applied',
    revision: typeof res.revision === 'number' ? res.revision : null,
  };
}

export async function cloudListDevices(
  cfg: CloudConfig,
  token: string
): Promise<CloudDevice[]> {
  const res = await fetch(
    `${cfg.origin}/rest/v1/revolvix_devices?select=id,label,platform,revoked_at&order=last_seen_at.desc,id&limit=100`,
    { headers: authHeaders(cfg, token) }
  );
  if (!res.ok) throw new Error('Could not load connected devices.');
  const rows = (await res.json()) as Array<{
    id: string;
    label: string;
    platform: 'android' | 'windows';
    revoked_at: string | null;
  }>;
  return rows.map((r) => ({
    id: r.id,
    label: r.label,
    platform: r.platform,
    revokedAt: r.revoked_at,
  }));
}

export async function cloudRevokeDevice(
  cfg: CloudConfig,
  token: string,
  deviceId: string,
  targetId: string
): Promise<void> {
  await rpc(cfg, token, 'revolvix_sync_revoke_device', {
    p_device_id: deviceId,
    p_target_id: targetId,
  });
}

export async function cloudPlayerAction(
  cfg: CloudConfig,
  token: string,
  deviceId: string,
  action: 'publish' | 'list' | 'send',
  data: Record<string, unknown>
): Promise<{ command?: string; accepted?: boolean; devices?: RemotePlaybackDevice[] }> {
  return rpc(cfg, token, 'revolvix_player', {
    p_device_id: deviceId,
    p_action: action,
    p_data: data,
  });
}
