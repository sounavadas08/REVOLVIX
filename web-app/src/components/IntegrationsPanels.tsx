import { useState } from 'react';
import {
  Cloud,
  Disc3,
  Download,
  ExternalLink,
  Laptop,
  ListPlus,
  Loader2,
  LogOut,
  Pause,
  Pencil,
  Play,
  Plus,
  Radio,
  RefreshCw,
  Search,
  Server,
  SkipBack,
  SkipForward,
  Smartphone,
  Trash2,
  User,
  X,
} from 'lucide-react';
import type {
  CloudConfig,
  CloudDevice,
  CloudSession,
  OpenSubsonicConfig,
  RemotePlaybackDevice,
  Track,
} from '../types';
import {
  cloudResendConfirmation,
  cloudSendPasswordReset,
  cloudSignIn,
  cloudSignUp,
  cloudUpdatePassword,
  cloudVerifyOtp,
  parseAuthVerificationInput,
  validateCloudConfig,
} from '../utils/cloudSync';
import {
  testOpenSubsonic,
  validateOpenSubsonicConfig,
} from '../utils/opensubsonic';
import {
  clearSpotifyToken,
  fetchSpotifyPlaylists,
  getDefaultSpotifyClientId,
  startSpotifyPkceLogin,
  type SpotifyPlaylistSummary,
} from '../utils/spotifyImport';

/* ── Track Context Menu Modal/Sheet ── */
interface TrackOptionsModalProps {
  track: Track;
  onClose: () => void;
  onPlayNext: () => void;
  onAddToQueue: () => void;
  onStartRadio: () => void;
  onFindPlayable: () => void;
  onGoToAlbum: () => void;
  onGoToArtist: () => void;
  onAddToPlaylist: () => void;
  onEditMetadata?: () => void;
  onDeleteLocal?: () => void;
}

export function TrackOptionsModal({
  track,
  onClose,
  onPlayNext,
  onAddToQueue,
  onStartRadio,
  onFindPlayable,
  onGoToAlbum,
  onGoToArtist,
  onAddToPlaylist,
  onEditMetadata,
  onDeleteLocal,
}: TrackOptionsModalProps) {
  const row = (icon: React.ReactNode, label: string, onClick: () => void, danger = false) => (
    <button
      onClick={() => {
        onClick();
        onClose();
      }}
      className={`w-full flex items-center gap-3 px-3.5 py-2.5 rounded-xl text-sm font-medium text-left cursor-pointer hover:bg-white/10 transition-colors ${
        danger ? 'text-red-400' : ''
      }`}
    >
      <span className="shrink-0 opacity-80">{icon}</span>
      <span>{label}</span>
    </button>
  );

  return (
    <div
      className="fixed inset-0 z-[75] flex items-center justify-center p-4 bg-black/65"
      onClick={onClose}
    >
      <div
        className="rx-glass w-full max-w-sm rounded-3xl p-4 space-y-2"
        onClick={(e) => e.stopPropagation()}
      >
        <div
          className="flex items-center gap-3 pb-3 px-1"
          style={{ borderBottom: '1px solid var(--rx-rim-soft)' }}
        >
          <img src={track.cover} alt={track.title} className="w-12 h-12 rounded-xl object-cover shrink-0" />
          <div className="min-w-0 flex-1">
            <div className="text-sm font-bold truncate">{track.title}</div>
            <div className="text-xs truncate" style={{ color: 'var(--rx-muted)' }}>
              {track.artist} · {track.formatLabel}
            </div>
          </div>
          <button
            onClick={onClose}
            className="p-1.5 rounded-lg hover:bg-white/10 cursor-pointer"
            style={{ color: 'var(--rx-muted)' }}
          >
            <X size={16} />
          </button>
        </div>

        <div className="space-y-0.5">
          {!track.metadataOnly && row(<Play size={16} />, 'Play next', onPlayNext)}
          {!track.metadataOnly && row(<ListPlus size={16} />, 'Add to queue', onAddToQueue)}
          {row(<Radio size={16} />, 'Start Song Radio', onStartRadio)}
          {track.metadataOnly && row(<Search size={16} />, 'Find playable stream', onFindPlayable)}
          {row(<Plus size={16} />, 'Add to playlist', onAddToPlaylist)}
          {track.album && row(<Disc3 size={16} />, `Go to album: ${track.album}`, onGoToAlbum)}
          {row(<User size={16} />, `Go to artist: ${track.artist}`, onGoToArtist)}

          {(track.source === 'builtin' || track.source === 'local' || (track.downloadable && track.audioUrl)) && (
            <a
              href={track.audioUrl}
              download={`${track.artist} - ${track.title}`}
              onClick={onClose}
              className="w-full flex items-center gap-3 px-3.5 py-2.5 rounded-xl text-sm font-medium hover:bg-white/10 transition-colors"
            >
              <Download size={16} className="opacity-80" />
              <span>Download audio</span>
            </a>
          )}

          {track.externalUrl && (
            <a
              href={track.externalUrl}
              target="_blank"
              rel="noreferrer"
              onClick={onClose}
              className="w-full flex items-center gap-3 px-3.5 py-2.5 rounded-xl text-sm font-medium hover:bg-white/10 transition-colors"
            >
              <ExternalLink size={16} className="opacity-80" />
              <span>Open source page</span>
            </a>
          )}

          {track.source === 'local' && onEditMetadata && row(<Pencil size={16} />, 'Edit metadata', onEditMetadata)}
          {track.source === 'local' &&
            onDeleteLocal &&
            row(<Trash2 size={16} />, 'Delete imported file', onDeleteLocal, true)}
        </div>
      </div>
    </div>
  );
}

/* ── Edit Local Track Metadata Modal ── */
interface MetadataEditorModalProps {
  track: Track;
  onCancel: () => void;
  onSave: (patch: Pick<Track, 'title' | 'artist' | 'album' | 'genre'>) => void;
}

export function MetadataEditorModal({ track, onCancel, onSave }: MetadataEditorModalProps) {
  const [title, setTitle] = useState(track.title);
  const [artist, setArtist] = useState(track.artist);
  const [album, setAlbum] = useState(track.album);
  const [genre, setGenre] = useState(track.genre);

  const inputStyle = {
    background: 'var(--rx-card)',
    border: '1px solid var(--rx-rim)',
    color: 'var(--rx-text)',
  };

  return (
    <div className="fixed inset-0 z-[75] flex items-center justify-center p-4 bg-black/65">
      <form
        onSubmit={(e) => {
          e.preventDefault();
          if (!title.trim()) return;
          onSave({
            title: title.trim(),
            artist: artist.trim() || 'Local Artist',
            album: album.trim() || 'Imported',
            genre: genre.trim() || 'Local',
          });
        }}
        className="rx-glass w-full max-w-md rounded-2xl p-6 space-y-3.5"
      >
        <div className="flex items-center justify-between">
          <h3 className="text-base font-bold">Edit track metadata</h3>
          <button type="button" onClick={onCancel} className="p-1.5 rounded-lg hover:bg-white/10 cursor-pointer">
            <X size={16} />
          </button>
        </div>

        {(
          [
            ['Title', title, setTitle],
            ['Artist', artist, setArtist],
            ['Album', album, setAlbum],
            ['Genre', genre, setGenre],
          ] as const
        ).map(([label, val, setter]) => (
          <label key={label} className="block space-y-1">
            <span className="text-xs font-semibold" style={{ color: 'var(--rx-muted)' }}>
              {label}
            </span>
            <input
              value={val}
              onChange={(e) => setter(e.target.value)}
              className="w-full px-3 py-2 rounded-xl text-sm outline-none"
              style={inputStyle}
            />
          </label>
        ))}

        <div className="flex justify-end gap-2 pt-2">
          <button type="button" onClick={onCancel} className="px-4 py-2 text-xs font-medium cursor-pointer">
            Cancel
          </button>
          <button
            type="submit"
            className="px-5 py-2 rounded-xl text-xs font-bold cursor-pointer"
            style={{ background: 'var(--rx-accent)', color: 'var(--rx-accent-ink)' }}
          >
            Save
          </button>
        </div>
      </form>
    </div>
  );
}

/* ── OpenSubsonic / Navidrome Server Settings Section ── */
interface ServerPanelProps {
  config: OpenSubsonicConfig | null;
  connectedVersion: string | null;
  onConnect: (cfg: OpenSubsonicConfig, version: string) => Promise<void>;
  onSyncPlaylists: () => Promise<void>;
  onDisconnect: () => void;
}

export function ServerPanel({
  config,
  connectedVersion,
  onConnect,
  onSyncPlaylists,
  onDisconnect,
}: ServerPanelProps) {
  const [origin, setOrigin] = useState(config?.origin ?? '');
  const [username, setUsername] = useState(config?.username ?? '');
  const [secret, setSecret] = useState(config?.secret ?? '');
  const [useApiKey, setUseApiKey] = useState(config?.useApiKey ?? false);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [status, setStatus] = useState<string | null>(null);

  const inputStyle = {
    background: 'var(--rx-elevated)',
    border: '1px solid var(--rx-rim)',
    color: 'var(--rx-text)',
  };

  const handleConnect = async (e: React.FormEvent) => {
    e.preventDefault();
    setError(null);
    setStatus(null);
    setBusy(true);
    try {
      const valid = validateOpenSubsonicConfig({ origin, username, secret, useApiKey });
      const version = await testOpenSubsonic(valid);
      await onConnect(valid, version);
      setStatus(`Connected (Subsonic v${version}).`);
    } catch (err) {
      setError(err instanceof Error ? err.message : 'Connection failed.');
    } finally {
      setBusy(false);
    }
  };

  return (
    <section
      className="rounded-2xl p-5 space-y-4"
      style={{ background: 'var(--rx-card)', border: '1px solid var(--rx-rim-soft)' }}
    >
      <div className="flex items-center justify-between gap-3">
        <div className="flex items-center gap-2.5">
          <Server size={19} style={{ color: 'var(--rx-accent)' }} />
          <div>
            <h2 className="font-bold text-base">OpenSubsonic Media Server</h2>
            <p className="text-xs" style={{ color: 'var(--rx-muted)' }}>
              Stream your own Navidrome, Subsonic, or compatible HTTPS server.
            </p>
          </div>
        </div>
        {connectedVersion && (
          <span
            className="text-[11px] font-semibold px-2.5 py-1 rounded-full shrink-0"
            style={{ background: 'rgba(104, 220, 146, 0.16)', color: 'var(--rx-accent)' }}
          >
            Connected
          </span>
        )}
      </div>

      {config && connectedVersion ? (
        <div className="flex flex-wrap items-center justify-between gap-3 text-xs">
          <div style={{ color: 'var(--rx-muted)' }}>
            <div className="font-semibold" style={{ color: 'var(--rx-text)' }}>
              {config.origin}
            </div>
            <div>API v{connectedVersion} · {config.useApiKey ? 'API key' : config.username}</div>
          </div>
          <div className="flex items-center gap-2">
            <button
              onClick={async () => {
                setBusy(true);
                setError(null);
                try {
                  await onSyncPlaylists();
                  setStatus('Server playlists synced.');
                } catch (err) {
                  setError(err instanceof Error ? err.message : 'Sync failed.');
                } finally {
                  setBusy(false);
                }
              }}
              disabled={busy}
              className="inline-flex items-center gap-1.5 px-3.5 py-1.5 rounded-xl font-semibold cursor-pointer"
              style={{ background: 'var(--rx-accent)', color: 'var(--rx-accent-ink)' }}
            >
              {busy ? <Loader2 size={13} className="animate-spin" /> : <RefreshCw size={13} />}
              Sync playlists
            </button>
            <button
              onClick={onDisconnect}
              className="px-3.5 py-1.5 rounded-xl font-semibold text-red-400 hover:bg-red-500/15 cursor-pointer"
              style={{ border: '1px solid var(--rx-rim)' }}
            >
              Disconnect
            </button>
          </div>
        </div>
      ) : (
        <form onSubmit={handleConnect} className="grid grid-cols-1 sm:grid-cols-2 gap-3">
          <input
            value={origin}
            onChange={(e) => setOrigin(e.target.value)}
            placeholder="https://music.example.com"
            className="sm:col-span-2 px-3 py-2 rounded-xl text-xs outline-none"
            style={inputStyle}
          />
          {!useApiKey && (
            <input
              value={username}
              onChange={(e) => setUsername(e.target.value)}
              placeholder="Username"
              className="px-3 py-2 rounded-xl text-xs outline-none"
              style={inputStyle}
            />
          )}
          <input
            type="password"
            value={secret}
            onChange={(e) => setSecret(e.target.value)}
            placeholder={useApiKey ? 'OpenSubsonic API key' : 'Password'}
            className={`px-3 py-2 rounded-xl text-xs outline-none ${useApiKey ? 'sm:col-span-2' : ''}`}
            style={inputStyle}
          />
          <div className="sm:col-span-2 flex flex-wrap items-center justify-between gap-2">
            <label className="inline-flex items-center gap-2 text-xs cursor-pointer" style={{ color: 'var(--rx-muted)' }}>
              <input
                type="checkbox"
                checked={useApiKey}
                onChange={(e) => setUseApiKey(e.target.checked)}
              />
              Use API key auth
            </label>
            <button
              type="submit"
              disabled={busy}
              className="inline-flex items-center gap-1.5 px-4 py-2 rounded-xl text-xs font-bold cursor-pointer disabled:opacity-50"
              style={{ background: 'var(--rx-accent)', color: 'var(--rx-accent-ink)' }}
            >
              {busy && <Loader2 size={13} className="animate-spin" />}
              Connect server
            </button>
          </div>
        </form>
      )}

      {error && <p className="text-xs text-red-400">{error}</p>}
      {status && <p className="text-xs" style={{ color: 'var(--rx-accent)' }}>{status}</p>}
    </section>
  );
}

/* ── REVOLVIX Account & Cross-Device Sync Panel (mirrors mobile/Windows AccountPage) ── */
type AccountMode = 'signin' | 'create' | 'confirm' | 'requestReset' | 'reset';

interface AccountPanelProps {
  config: CloudConfig | null;
  session: CloudSession | null;
  devices: CloudDevice[];
  remoteDevices: RemotePlaybackDevice[];
  syncBusy: boolean;
  deviceId: string;
  onSaveConfig: (cfg: CloudConfig | null) => void;
  onSessionChange: (session: CloudSession | null) => void;
  onSyncNow: () => Promise<void>;
  onRevokeDevice: (id: string) => Promise<void>;
  onRemoteCommand: (device: RemotePlaybackDevice, command: 'play' | 'pause' | 'next' | 'previous') => Promise<void>;
}

export function AccountPanel({
  config,
  session,
  devices,
  remoteDevices,
  syncBusy,
  deviceId,
  onSaveConfig,
  onSessionChange,
  onSyncNow,
  onRevokeDevice,
  onRemoteCommand,
}: AccountPanelProps) {
  const [urlInput, setUrlInput] = useState(config?.origin ?? '');
  const [keyInput, setKeyInput] = useState(config?.publishableKey ?? '');
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const [code, setCode] = useState('');
  const [mode, setMode] = useState<AccountMode>('signin');
  const [busy, setBusy] = useState(false);
  const [msg, setMsg] = useState<string | null>(null);
  const [err, setErr] = useState<string | null>(null);

  const changeMode = (next: AccountMode) => {
    setPassword('');
    setCode('');
    setErr(null);
    setMsg(null);
    setMode(next);
  };

  const inputStyle = {
    background: 'var(--rx-elevated)',
    border: '1px solid var(--rx-rim)',
    color: 'var(--rx-text)',
  };

  const submitLabel =
    mode === 'signin'
      ? 'Sign in'
      : mode === 'create'
        ? 'Create account'
        : mode === 'confirm'
          ? 'Confirm email'
          : mode === 'requestReset'
            ? 'Send recovery email'
            : 'Reset password';

  const handleSaveCfg = (e: React.FormEvent) => {
    e.preventDefault();
    setErr(null);
    setMsg(null);
    try {
      const valid = validateCloudConfig({ origin: urlInput, publishableKey: keyInput });
      onSaveConfig(valid);
      setMsg('Cloud server updated.');
    } catch (error) {
      setErr(error instanceof Error ? error.message : 'Invalid server configuration.');
    }
  };

  const handleAuth = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!config) return;
    setBusy(true);
    setErr(null);
    setMsg(null);
    try {
      if (mode === 'signin') {
        const sess = await cloudSignIn(config, email, password);
        onSessionChange(sess);
        setPassword('');
      } else if (mode === 'create') {
        const res = await cloudSignUp(config, email, password);
        if (res.session) {
          onSessionChange(res.session);
        } else {
          changeMode('confirm');
          setMsg('Check your email for the confirmation link or code.');
        }
      } else if (mode === 'confirm') {
        const parsed = parseAuthVerificationInput(code);
        if (!parsed.otp && !parsed.code && !parsed.accessToken) {
          throw new Error('Enter the code or paste the link from your email.');
        }
        if (parsed.accessToken) {
          setMsg('Email link detected. Please sign in with your email and password.');
          changeMode('signin');
          return;
        }
        const sess = await cloudVerifyOtp(config, email, parsed.otp ?? parsed.code!, 'signup');
        onSessionChange(sess);
      } else if (mode === 'requestReset') {
        await cloudSendPasswordReset(config, email);
        changeMode('reset');
        setMsg('Check your email for the recovery link or code.');
      } else {
        const parsed = parseAuthVerificationInput(code);
        if (!parsed.otp && !parsed.code) {
          throw new Error('Enter the reset code or link from your email.');
        }
        const sess = await cloudVerifyOtp(config, email, parsed.otp ?? parsed.code!, 'recovery');
        await cloudUpdatePassword(config, sess.accessToken, password);
        onSessionChange(sess);
        setMsg('Password updated.');
      }
    } catch (error) {
      setErr(error instanceof Error ? error.message : 'Authentication failed.');
    } finally {
      setBusy(false);
    }
  };

  const needsCode = mode === 'confirm' || mode === 'reset';
  const needsPassword = mode !== 'confirm' && mode !== 'requestReset';

  return (
    <section
      className="rounded-3xl p-6 sm:p-7 space-y-5"
      style={{ background: 'var(--rx-card)', border: '1px solid var(--rx-rim-soft)' }}
    >
      {!config ? (
        <form onSubmit={handleSaveCfg} className="space-y-3">
          <p className="text-sm" style={{ color: 'var(--rx-muted)' }}>
            Online accounts are not configured in this build yet. Add your Supabase project URL and
            public publishable key to enable sign-in.
          </p>
          <input
            value={urlInput}
            onChange={(e) => setUrlInput(e.target.value)}
            placeholder="https://YOUR-PROJECT.supabase.co"
            className="w-full px-3.5 py-2.5 rounded-xl text-sm outline-none"
            style={inputStyle}
          />
          <input
            value={keyInput}
            onChange={(e) => setKeyInput(e.target.value)}
            placeholder="sb_publishable_..."
            className="w-full px-3.5 py-2.5 rounded-xl text-sm outline-none"
            style={inputStyle}
          />
          <button
            type="submit"
            className="w-full py-2.5 rounded-full text-sm font-bold cursor-pointer"
            style={{ background: 'var(--rx-accent)', color: 'var(--rx-accent-ink)' }}
          >
            Save server settings
          </button>
        </form>
      ) : !session ? (
        <div className="space-y-5">
          <p className="text-sm leading-relaxed" style={{ color: 'var(--rx-muted)' }}>
            Use the same account on Windows, Android, and Web to restore your listening history and
            continue from your saved position.
          </p>

          <form onSubmit={handleAuth} className="space-y-3.5">
            <label className="block space-y-1.5">
              <span className="text-xs font-medium" style={{ color: 'var(--rx-muted)' }}>
                Email
              </span>
              <input
                type="email"
                required
                readOnly={busy}
                autoComplete="email"
                value={email}
                onChange={(e) => setEmail(e.target.value)}
                placeholder="you@example.com"
                className="w-full px-3.5 py-2.5 rounded-xl text-sm outline-none"
                style={inputStyle}
              />
            </label>

            {mode === 'confirm' && (
              <p className="text-xs leading-relaxed" style={{ color: 'var(--rx-muted)' }}>
                Open the confirmation link in your email to verify, then return to sign in — or
                paste the code or redirect link below.
              </p>
            )}

            {needsCode && (
              <label className="block space-y-1.5">
                <span className="text-xs font-medium" style={{ color: 'var(--rx-muted)' }}>
                  Code or link from email
                </span>
                <input
                  required
                  readOnly={busy}
                  autoComplete="one-time-code"
                  value={code}
                  onChange={(e) => setCode(e.target.value)}
                  placeholder="Enter code or paste link"
                  className="w-full px-3.5 py-2.5 rounded-xl text-sm outline-none"
                  style={inputStyle}
                />
              </label>
            )}

            {needsPassword && (
              <label className="block space-y-1.5">
                <span className="text-xs font-medium" style={{ color: 'var(--rx-muted)' }}>
                  {mode === 'reset' ? 'New password' : 'Password'}
                </span>
                <input
                  type="password"
                  required
                  readOnly={busy}
                  autoComplete={mode === 'signin' ? 'current-password' : 'new-password'}
                  value={password}
                  onChange={(e) => setPassword(e.target.value)}
                  placeholder={mode === 'reset' ? 'Choose a new password' : 'Password'}
                  className="w-full px-3.5 py-2.5 rounded-xl text-sm outline-none"
                  style={inputStyle}
                />
              </label>
            )}

            <button
              type="submit"
              disabled={busy}
              className="w-full py-2.5 mt-1 rounded-full text-sm font-bold cursor-pointer disabled:opacity-50 flex items-center justify-center gap-2"
              style={{ background: 'var(--rx-accent)', color: 'var(--rx-accent-ink)' }}
            >
              {busy && <Loader2 size={15} className="animate-spin" />}
              {busy ? 'Please wait…' : submitLabel}
            </button>
          </form>

          <div className="flex flex-col items-center gap-2 text-xs font-semibold">
            {mode === 'signin' ? (
              <>
                <button
                  type="button"
                  disabled={busy}
                  onClick={() => changeMode('create')}
                  className="hover:underline cursor-pointer"
                  style={{ color: 'var(--rx-accent)' }}
                >
                  Create an account
                </button>
                <button
                  type="button"
                  disabled={busy}
                  onClick={() => changeMode('confirm')}
                  className="hover:underline cursor-pointer"
                  style={{ color: 'var(--rx-muted)' }}
                >
                  Confirm with code or link
                </button>
                <button
                  type="button"
                  disabled={busy}
                  onClick={() => changeMode('requestReset')}
                  className="hover:underline cursor-pointer"
                  style={{ color: 'var(--rx-muted)' }}
                >
                  Forgot password?
                </button>
              </>
            ) : (
              <>
                <button
                  type="button"
                  disabled={busy}
                  onClick={() => changeMode('signin')}
                  className="hover:underline cursor-pointer"
                  style={{ color: 'var(--rx-accent)' }}
                >
                  {mode === 'confirm' ? 'I already clicked the link — Sign in' : 'Back to sign in'}
                </button>
                {mode === 'confirm' && (
                  <button
                    type="button"
                    disabled={busy || !email.trim().includes('@')}
                    onClick={async () => {
                      setBusy(true);
                      setErr(null);
                      try {
                        await cloudResendConfirmation(config, email);
                        setMsg('Confirmation email sent.');
                      } catch (error) {
                        setErr(error instanceof Error ? error.message : 'Failed to resend.');
                      } finally {
                        setBusy(false);
                      }
                    }}
                    className="hover:underline cursor-pointer disabled:opacity-40"
                    style={{ color: 'var(--rx-muted)' }}
                  >
                    Resend confirmation email
                  </button>
                )}
                {mode === 'reset' && (
                  <button
                    type="button"
                    disabled={busy}
                    onClick={() => changeMode('requestReset')}
                    className="hover:underline cursor-pointer"
                    style={{ color: 'var(--rx-muted)' }}
                  >
                    Request a new reset email
                  </button>
                )}
              </>
            )}
          </div>

          <details className="pt-2 text-xs" style={{ borderTop: '1px solid var(--rx-rim-soft)' }}>
            <summary className="cursor-pointer select-none" style={{ color: 'var(--rx-muted)' }}>
              Advanced server settings
            </summary>
            <form onSubmit={handleSaveCfg} className="mt-3 space-y-2">
              <input
                value={urlInput}
                onChange={(e) => setUrlInput(e.target.value)}
                placeholder="https://YOUR-PROJECT.supabase.co"
                className="w-full px-3 py-2 rounded-xl text-xs outline-none"
                style={inputStyle}
              />
              <input
                value={keyInput}
                onChange={(e) => setKeyInput(e.target.value)}
                placeholder="sb_publishable_..."
                className="w-full px-3 py-2 rounded-xl text-xs outline-none"
                style={inputStyle}
              />
              <button
                type="submit"
                className="px-3.5 py-1.5 rounded-lg text-xs font-semibold cursor-pointer"
                style={{ background: 'var(--rx-elevated)', border: '1px solid var(--rx-rim)' }}
              >
                Update server
              </button>
            </form>
          </details>
        </div>
      ) : (
        <div className="space-y-4">
          <div className="flex flex-wrap items-center justify-between gap-3">
            <div className="flex items-center gap-3 min-w-0">
              {session.avatarUrl ? (
                <img src={session.avatarUrl} alt="" className="w-11 h-11 rounded-full object-cover shrink-0" />
              ) : (
                <div
                  className="w-11 h-11 rounded-full flex items-center justify-center font-bold text-sm shrink-0"
                  style={{ background: 'rgba(104, 220, 146, 0.18)', color: 'var(--rx-accent)' }}
                >
                  {(session.displayName || session.email || 'R').slice(0, 1).toUpperCase()}
                </div>
              )}
              <div className="min-w-0">
                <div className="text-sm font-bold truncate">{session.displayName || session.email}</div>
                <div className="text-xs truncate" style={{ color: 'var(--rx-muted)' }}>
                  {session.email}
                </div>
              </div>
            </div>
            <button
              onClick={() => onSessionChange(null)}
              className="inline-flex items-center gap-1.5 px-3 py-1.5 rounded-full text-xs font-semibold cursor-pointer hover:bg-white/10"
              style={{ border: '1px solid var(--rx-rim)' }}
            >
              <LogOut size={13} />
              Sign out
            </button>
          </div>

          <div
            className="flex items-center justify-between gap-3 py-3"
            style={{ borderTop: '1px solid var(--rx-rim-soft)', borderBottom: '1px solid var(--rx-rim-soft)' }}
          >
            <div className="flex items-center gap-2 text-xs" style={{ color: 'var(--rx-muted)' }}>
              <Cloud size={15} style={{ color: 'var(--rx-accent)' }} />
              <span>{syncBusy ? 'Syncing…' : 'Up to date'}</span>
            </div>
            <button
              onClick={onSyncNow}
              disabled={syncBusy}
              className="inline-flex items-center gap-1.5 px-4 py-1.5 rounded-full text-xs font-bold cursor-pointer disabled:opacity-50"
              style={{ background: 'var(--rx-accent)', color: 'var(--rx-accent-ink)' }}
            >
              {syncBusy ? <Loader2 size={13} className="animate-spin" /> : <RefreshCw size={13} />}
              Sync now
            </button>
          </div>

          {remoteDevices.length > 0 && (
            <div className="space-y-2">
              <div className="text-[11px] font-semibold uppercase tracking-wider" style={{ color: 'var(--rx-muted)' }}>
                Active Playback
              </div>
              {remoteDevices.map((rd) => (
                <div
                  key={rd.id}
                  className="flex items-center justify-between gap-2 p-3 rounded-xl text-xs"
                  style={{ background: 'var(--rx-elevated)', border: '1px solid var(--rx-rim-soft)' }}
                >
                  <div className="min-w-0">
                    <div className="font-semibold flex items-center gap-1.5">
                      {rd.platform === 'android' ? <Smartphone size={13} /> : <Laptop size={13} />}
                      {rd.label}
                    </div>
                    <div className="truncate" style={{ color: 'var(--rx-muted)' }}>
                      {rd.title ? `${rd.title} · ${rd.artist}` : 'Idle'}
                    </div>
                  </div>
                  <div className="flex items-center gap-1 shrink-0">
                    <button
                      onClick={() => onRemoteCommand(rd, 'previous')}
                      className="p-1.5 rounded-lg hover:bg-white/10 cursor-pointer"
                      aria-label="Remote previous"
                    >
                      <SkipBack size={14} />
                    </button>
                    <button
                      onClick={() => onRemoteCommand(rd, rd.playing ? 'pause' : 'play')}
                      className="p-1.5 rounded-lg hover:bg-white/10 cursor-pointer"
                      style={{ color: 'var(--rx-accent)' }}
                      aria-label="Remote play or pause"
                    >
                      {rd.playing ? <Pause size={14} /> : <Play size={14} />}
                    </button>
                    <button
                      onClick={() => onRemoteCommand(rd, 'next')}
                      className="p-1.5 rounded-lg hover:bg-white/10 cursor-pointer"
                      aria-label="Remote next"
                    >
                      <SkipForward size={14} />
                    </button>
                  </div>
                </div>
              ))}
            </div>
          )}

          {devices.length > 0 && (
            <div className="space-y-1.5">
              <div className="text-[11px] font-semibold uppercase tracking-wider" style={{ color: 'var(--rx-muted)' }}>
                Connected Devices ({devices.length})
              </div>
              {devices.map((d) => (
                <div
                  key={d.id}
                  className="flex items-center justify-between gap-2 px-3 py-2 rounded-xl text-xs"
                  style={{ background: 'var(--rx-elevated)' }}
                >
                  <div className="flex items-center gap-2 min-w-0">
                    {d.platform === 'android' ? <Smartphone size={13} /> : <Laptop size={13} />}
                    <span className="truncate font-medium">
                      {d.label} {d.id === deviceId ? '(This browser)' : ''}
                    </span>
                  </div>
                  {d.revokedAt ? (
                    <span className="text-[11px] opacity-60">Unlinked</span>
                  ) : d.id !== deviceId ? (
                    <button
                      onClick={() => onRevokeDevice(d.id)}
                      className="text-red-400 hover:underline cursor-pointer"
                    >
                      Unlink
                    </button>
                  ) : null}
                </div>
              ))}
            </div>
          )}
        </div>
      )}

      {err && <p className="text-xs text-red-400">{err}</p>}
      {msg && <p className="text-xs" style={{ color: 'var(--rx-accent)' }}>{msg}</p>}
    </section>
  );
}

/* ── Spotify Playlist Import Panel (PKCE) ── */
interface SpotifyPanelProps {
  token: string | null;
  onTokenCleared: () => void;
  onImportPlaylist: (summary: SpotifyPlaylistSummary) => Promise<void>;
}

export function SpotifyPanel({ token, onTokenCleared, onImportPlaylist }: SpotifyPanelProps) {
  const [clientId, setClientId] = useState(
    () => localStorage.getItem('revolvix.web.spotifyClientId') || getDefaultSpotifyClientId()
  );
  const [lists, setLists] = useState<SpotifyPlaylistSummary[]>([]);
  const [busy, setBusy] = useState(false);
  const [importingId, setImportingId] = useState<string | null>(null);
  const [err, setErr] = useState<string | null>(null);

  const handleLogin = async () => {
    setErr(null);
    try {
      localStorage.setItem('revolvix.web.spotifyClientId', clientId.trim());
      await startSpotifyPkceLogin(clientId);
    } catch (error) {
      setErr(error instanceof Error ? error.message : 'Spotify login failed.');
    }
  };

  const handleLoadLists = async () => {
    if (!token) return;
    setBusy(true);
    setErr(null);
    try {
      setLists(await fetchSpotifyPlaylists(token));
    } catch (error) {
      setErr(error instanceof Error ? error.message : 'Could not fetch playlists.');
    } finally {
      setBusy(false);
    }
  };

  return (
    <section
      className="rounded-2xl p-5 space-y-3.5"
      style={{ background: 'var(--rx-card)', border: '1px solid var(--rx-rim-soft)' }}
    >
      <div className="flex items-center justify-between gap-2">
        <div>
          <h2 className="font-bold text-base">Spotify Playlist Import (PKCE)</h2>
          <p className="text-xs" style={{ color: 'var(--rx-muted)' }}>
            Uses browser OAuth PKCE with your own Spotify Client ID. Imported tracks auto-match
            against your Library, Audius, and iTunes previews.
          </p>
        </div>
        {token && (
          <button
            onClick={() => {
              clearSpotifyToken();
              setLists([]);
              onTokenCleared();
            }}
            className="text-xs text-red-400 hover:underline cursor-pointer shrink-0"
          >
            Disconnect
          </button>
        )}
      </div>

      {!token ? (
        <div className="flex flex-wrap gap-2">
          <input
            value={clientId}
            onChange={(e) => setClientId(e.target.value)}
            placeholder="Spotify Client ID (add redirect URI: current origin)"
            className="flex-1 min-w-[220px] px-3 py-2 rounded-xl text-xs outline-none"
            style={{
              background: 'var(--rx-elevated)',
              border: '1px solid var(--rx-rim)',
              color: 'var(--rx-text)',
            }}
          />
          <button
            onClick={handleLogin}
            className="px-4 py-2 rounded-xl text-xs font-bold cursor-pointer"
            style={{ background: 'var(--rx-accent)', color: 'var(--rx-accent-ink)' }}
          >
            Connect Spotify
          </button>
        </div>
      ) : (
        <div className="space-y-3">
          <button
            onClick={handleLoadLists}
            disabled={busy}
            className="inline-flex items-center gap-1.5 px-4 py-2 rounded-xl text-xs font-bold cursor-pointer"
            style={{ background: 'var(--rx-accent)', color: 'var(--rx-accent-ink)' }}
          >
            {busy && <Loader2 size={13} className="animate-spin" />}
            Load my Spotify playlists
          </button>
          {lists.length > 0 && (
            <div className="grid grid-cols-1 sm:grid-cols-2 gap-2 max-h-64 overflow-y-auto">
              {lists.map((pl) => (
                <div
                  key={pl.id}
                  className="flex items-center justify-between gap-2 p-2.5 rounded-xl text-xs"
                  style={{ background: 'var(--rx-elevated)' }}
                >
                  <div className="min-w-0">
                    <div className="font-semibold truncate">{pl.name}</div>
                    <div style={{ color: 'var(--rx-muted)' }}>{pl.trackCount} tracks</div>
                  </div>
                  <button
                    disabled={importingId === pl.id}
                    onClick={async () => {
                      setImportingId(pl.id);
                      try {
                        await onImportPlaylist(pl);
                      } finally {
                        setImportingId(null);
                      }
                    }}
                    className="px-3 py-1 rounded-lg font-bold cursor-pointer shrink-0 disabled:opacity-50"
                    style={{ background: 'var(--rx-accent)', color: 'var(--rx-accent-ink)' }}
                  >
                    {importingId === pl.id ? 'Matching…' : 'Import'}
                  </button>
                </div>
              ))}
            </div>
          )}
        </div>
      )}
      {err && <p className="text-xs text-red-400">{err}</p>}
    </section>
  );
}
