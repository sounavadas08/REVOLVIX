import { useEffect, useMemo, useState } from 'react';
import {
  ArrowLeft,
  ChevronLeft,
  ChevronRight,
  Clock,
  Disc3,
  Download,
  FileUp,
  FolderOpen,
  Heart,
  Loader2,
  Menu,
  Mic,
  Moon,
  Pencil,
  Play,
  Plus,
  Radio,
  RotateCcw,
  Search as SearchIcon,
  Server,
  Shuffle,
  SlidersHorizontal,
  Sun,
  Trash2,
  Upload,
  User,
  X,
} from 'lucide-react';
import type {
  AppView,
  AudioPipelineSettings,
  CloudConfig,
  CloudDevice,
  CloudSession,
  LibraryTab,
  OpenSubsonicConfig,
  PlaybackCheckpoint,
  Playlist,
  RemotePlaybackDevice,
  SearchScope,
  Track,
  UiTier,
} from '../types';
import { BROWSE_CATEGORIES } from '../data/catalog';
import { formatTime, formatTotalDuration, greetingForHour } from '../utils/format';
import { indexLibrary, indexPlaylists, localMatches, predict } from '../utils/search';
import { useCatalogSearch } from '../utils/useCatalogSearch';
import { SearchBox } from './SearchBox';
import { fetchAudiusTrending } from '../utils/online';
import { exportPlaylistM3u8 } from '../utils/playlistIo';
import type { SpotifyPlaylistSummary } from '../utils/spotifyImport';
import { EQ_PRESETS } from '../utils/audioEngine';
import { AccountPanel, ServerPanel, SpotifyPanel } from './IntegrationsPanels';
import { Logo } from './Logo';
import { TrackTable } from './TrackTable';

interface MainContentProps {
  onFindBackup: (query: string) => void;
  view: AppView;
  canGoBack: boolean;
  canGoForward: boolean;
  tracks: Track[];
  playlists: Playlist[];
  likedIds: Set<string>;
  recentIds: string[];
  checkpoints: Record<string, PlaybackCheckpoint>;
  searchHistory: string[];
  searchQuery: string;
  searchScope: SearchScope;
  searchInputRef: React.RefObject<HTMLInputElement>;
  currentTrackId: string | null;
  isPlaying: boolean;
  theme: 'dark' | 'light';
  uiTier: UiTier;
  reduceMotion: boolean;
  pipeline: AudioPipelineSettings;
  // Integrations
  serverConfig: OpenSubsonicConfig | null;
  serverVersion: string | null;
  serverPlaylists: Playlist[];
  cloudConfig: CloudConfig | null;
  cloudSession: CloudSession | null;
  cloudDevices: CloudDevice[];
  remoteDevices: RemotePlaybackDevice[];
  cloudSyncBusy: boolean;
  deviceId: string;
  spotifyToken: string | null;
  // Callbacks
  onOpenMobileMenu: () => void;
  onGoBack: () => void;
  onGoForward: () => void;
  onNavigate: (view: AppView) => void;
  onSearchQueryChange: (q: string) => void;
  onSearchScopeChange: (scope: SearchScope) => void;
  onCommitSearchHistory: (q: string) => void;
  onRemoveSearchHistory: (q: string) => void;
  onClearSearchHistory: () => void;
  onPlayList: (tracks: Track[], startIndex: number, startAtSec?: number) => void;
  onPlayPlaylist: (playlist: Playlist, shuffle?: boolean) => void;
  onToggleLike: (track: Track) => void;
  onAddToQueue: (track: Track) => void;
  onOpenAddToPlaylist: (track: Track) => void;
  onOpenTrackMenu: (track: Track) => void;
  onCreatePlaylist: () => void;
  onRenamePlaylist: (playlist: Playlist) => void;
  onDeletePlaylist: (playlistId: string) => void;
  onOpenAddTracksModal: (playlist: Playlist) => void;
  onMovePlaylistTrack: (playlistId: string, index: number, delta: -1 | 1) => void;
  onRemovePlaylistTrack: (playlistId: string, index: number) => void;
  onClearRecent: () => void;
  onImportAudio: () => void;
  onImportFolder: () => void;
  onImportPlaylistFile: () => void;
  onToggleTheme: () => void;
  onUiTierChange: (tier: UiTier) => void;
  onToggleReduceMotion: () => void;
  onOpenAudioPipeline: () => void;
  onExportLibrary: () => void;
  onResetDemoData: () => void;
  onServerConnect: (cfg: OpenSubsonicConfig, version: string) => Promise<void>;
  onServerSyncPlaylists: () => Promise<void>;
  onServerDisconnect: () => void;
  onSaveCloudConfig: (cfg: CloudConfig | null) => void;
  onCloudSessionChange: (session: CloudSession | null) => void;
  onCloudSyncNow: () => Promise<void>;
  onCloudRevokeDevice: (id: string) => Promise<void>;
  onCloudRemoteCommand: (device: RemotePlaybackDevice, command: 'play' | 'pause' | 'next' | 'previous') => Promise<void>;
  onSpotifyTokenCleared: () => void;
  onSpotifyImportPlaylist: (summary: SpotifyPlaylistSummary) => Promise<void>;
  onStartRadioFromTrack: (track: Track) => void;
}

const TIER_INFO: Array<{
  id: UiTier;
  title: string;
  subtitle: string;
  detail: string;
}> = [
  {
    id: 'ultra',
    title: 'Ultra',
    subtitle: 'Liquid glass & full motion',
    detail: 'Deep backdrop blur, specular rims, lift hover, and morphing toggles.',
  },
  {
    id: 'balanced',
    title: 'Balanced',
    subtitle: 'Frosted glass & lighter motion',
    detail: 'Smooth translucent surfaces with calmer transitions for everyday devices.',
  },
  {
    id: 'performance',
    title: 'Performance',
    subtitle: 'No glass blur & instant response',
    detail: 'Solid tinted cards with minimal animations for maximum frame rate.',
  },
];

const SHORTCUTS: Array<{ keys: string; action: string }> = [
  { keys: 'Space', action: 'Play / Pause' },
  { keys: 'Ctrl + K / F', action: 'Focus search' },
  { keys: '← / →', action: 'Seek −5s / +5s' },
  { keys: '↑ / ↓', action: 'Volume −5% / +5%' },
  { keys: 'M', action: 'Mute / Unmute' },
  { keys: 'L', action: 'Like current song' },
  { keys: 'F', action: 'Toggle fullscreen player' },
  { keys: 'Esc', action: 'Close overlays' },
];

const HOME_GENRES = ['All', 'Electronic', 'Indie', 'Pop', 'Chill', 'Focus', 'Workout'];

export function MainContent(props: MainContentProps) {
  const {
    view,
    canGoBack,
    canGoForward,
    tracks,
    playlists,
    likedIds,
    recentIds,
    checkpoints,
    searchHistory,
    searchQuery,
    searchScope,
    searchInputRef,
    currentTrackId,
    isPlaying,
    theme,
    uiTier,
    reduceMotion,
    pipeline,
    serverConfig,
    serverVersion,
    serverPlaylists,
    cloudConfig,
    cloudSession,
    cloudDevices,
    remoteDevices,
    cloudSyncBusy,
    deviceId,
    spotifyToken,
    onOpenMobileMenu,
    onGoBack,
    onGoForward,
    onNavigate,
    onSearchQueryChange,
    onSearchScopeChange,
    onCommitSearchHistory,
    onRemoveSearchHistory,
    onClearSearchHistory,
    onPlayList,
    onPlayPlaylist,
    onToggleLike,
    onAddToQueue,
    onOpenAddToPlaylist,
    onOpenTrackMenu,
    onCreatePlaylist,
    onRenamePlaylist,
    onDeletePlaylist,
    onOpenAddTracksModal,
    onMovePlaylistTrack,
    onRemovePlaylistTrack,
    onClearRecent,
    onImportAudio,
    onImportFolder,
    onImportPlaylistFile,
    onToggleTheme,
    onUiTierChange,
    onToggleReduceMotion,
    onOpenAudioPipeline,
    onExportLibrary,
    onResetDemoData,
    onServerConnect,
    onServerSyncPlaylists,
    onServerDisconnect,
    onSaveCloudConfig,
    onCloudSessionChange,
    onCloudSyncNow,
    onCloudRevokeDevice,
    onCloudRemoteCommand,
    onSpotifyTokenCleared,
    onSpotifyImportPlaylist,
    onStartRadioFromTrack,
  } = props;

  const [homeGenre, setHomeGenre] = useState('All');
  const [trendingTracks, setTrendingTracks] = useState<Track[]>([]);
  const [trendingLoading, setTrendingLoading] = useState(false);

  const [onlineError, setOnlineError] = useState<string | null>(null);
  const [listeningVoice, setListeningVoice] = useState(false);

  const [confirmDeleteId, setConfirmDeleteId] = useState<string | null>(null);
  const [confirmReset, setConfirmReset] = useState(false);


  const trackMap = useMemo(() => {
    const map = new Map<string, Track>();
    for (const t of tracks) map.set(t.id, t);
    return map;
  }, [tracks]);

  const likedTracks = useMemo(
    () => tracks.filter((t) => likedIds.has(t.id)),
    [tracks, likedIds]
  );

  const recentTracks = useMemo(() => {
    const out: Track[] = [];
    for (const id of recentIds) {
      const t = trackMap.get(id);
      if (t) out.push(t);
    }
    return out;
  }, [recentIds, trackMap]);

  const latestResume = useMemo(() => {
    const items = Object.values(checkpoints)
      .filter((c) => c.positionSec > 5 && trackMap.has(c.trackId))
      .sort((a, b) => b.updatedAt - a.updatedAt);
    if (items.length === 0) return null;
    const cp = items[0];
    const track = trackMap.get(cp.trackId);
    return track ? { cp, track } : null;
  }, [checkpoints, trackMap]);

  const albums = useMemo(() => {
    const map = new Map<string, { name: string; artist: string; cover: string; tracks: Track[] }>();
    for (const t of tracks) {
      const key = t.album || 'Single';
      const existing = map.get(key);
      if (existing) existing.tracks.push(t);
      else map.set(key, { name: key, artist: t.artist, cover: t.cover, tracks: [t] });
    }
    return Array.from(map.values()).sort((a, b) => a.name.localeCompare(b.name));
  }, [tracks]);

  const artists = useMemo(() => {
    const map = new Map<string, { name: string; cover: string; tracks: Track[] }>();
    for (const t of tracks) {
      const key = t.artist || 'Unknown Artist';
      const existing = map.get(key);
      if (existing) existing.tracks.push(t);
      else map.set(key, { name: key, cover: t.cover, tracks: [t] });
    }
    return Array.from(map.values()).sort((a, b) => a.name.localeCompare(b.name));
  }, [tracks]);

  // Live Trending shelf from Audius (public API, graceful offline fallback)
  useEffect(() => {
    const controller = new AbortController();
    setTrendingLoading(true);
    fetchAudiusTrending(10, controller.signal)
      .then((res) => {
        if (!controller.signal.aborted) setTrendingTracks(res);
      })
      .finally(() => {
        if (!controller.signal.aborted) setTrendingLoading(false);
      });
    return () => controller.abort();
  }, []);

  useEffect(() => {
    setConfirmDeleteId(null);
    setConfirmReset(false);
  }, [view.kind, view.kind === 'playlist' ? view.id : '']);

  const query = view.kind === 'search' ? searchQuery.trim() : '';
  const catalog = useCatalogSearch(query, searchScope, serverVersion ? serverConfig : null);
  const onlineLoading = catalog.loading;
  const searching = view.kind === 'search';
  const libraryIndex = useMemo(() => searching ? indexLibrary(tracks) : [], [tracks, searching]);
  const playlistIndex = useMemo(() => searching ? indexPlaylists(playlists) : [], [playlists, searching]);
  const fuzzyTracks = useMemo(() => searchScope === 'all' || searchScope === 'library'
    ? localMatches(libraryIndex, query) : [], [libraryIndex, query, searchScope]);
  const fuzzyPlaylists = useMemo(() => searchScope === 'all' || searchScope === 'playlists'
    ? localMatches(playlistIndex, query) : [], [playlistIndex, query, searchScope]);
  const suggestions = predict(query, searchHistory,
    [...catalog.results, ...fuzzyTracks.slice(0, 18)], fuzzyPlaylists);

  const handleVoiceSearch = () => {
    const SpeechRec =
      (window as unknown as { SpeechRecognition?: new () => unknown; webkitSpeechRecognition?: new () => unknown })
        .SpeechRecognition ||
      (window as unknown as { webkitSpeechRecognition?: new () => unknown }).webkitSpeechRecognition;
    if (!SpeechRec) {
      setOnlineError('Voice search is not supported in this browser.');
      return;
    }
    const rec = new SpeechRec() as {
      lang: string;
      interimResults: boolean;
      onresult: (ev: { results: ArrayLike<ArrayLike<{ transcript: string }>> }) => void;
      onerror: () => void;
      onend: () => void;
      start: () => void;
    };
    rec.lang = navigator.language || 'en-US';
    rec.interimResults = false;
    setListeningVoice(true);
    rec.onresult = (ev) => {
      const text = ev.results?.[0]?.[0]?.transcript?.trim();
      if (text) {
        onSearchQueryChange(text);
        onCommitSearchHistory(text);
      }
    };
    rec.onerror = () => setListeningVoice(false);
    rec.onend = () => setListeningVoice(false);
    try {
      rec.start();
    } catch {
      setListeningVoice(false);
    }
  };

  const homeFilteredTracks = useMemo(() => {
    if (homeGenre === 'All') return tracks;
    return tracks.filter((t) => t.genre.toLowerCase().includes(homeGenre.toLowerCase()));
  }, [tracks, homeGenre]);

  const jumpBackInTiles = useMemo(() => {
    type Tile =
      | { kind: 'liked'; id: string; title: string; subtitle: string; cover?: string }
      | { kind: 'track'; id: string; title: string; subtitle: string; cover: string; track: Track }
      | { kind: 'playlist'; id: string; title: string; subtitle: string; cover: string; playlist: Playlist };

    const tiles: Tile[] = [];
    for (const t of recentTracks.slice(0, 2)) {
      tiles.push({
        kind: 'track',
        id: `recent-${t.id}`,
        title: t.title,
        subtitle: t.artist,
        cover: t.cover,
        track: t,
      });
    }
    tiles.push({
      kind: 'liked',
      id: 'liked-tile',
      title: 'Liked Songs',
      subtitle: `${likedTracks.length} saved`,
    });
    for (const pl of playlists) {
      if (tiles.length >= 6) break;
      const firstTrack = pl.trackIds.map((id) => trackMap.get(id)).find(Boolean);
      tiles.push({
        kind: 'playlist',
        id: pl.id,
        title: pl.name,
        subtitle: `${pl.trackIds.length} songs`,
        cover: pl.cover || firstTrack?.cover || '/media/coastline-echo.jpg',
        playlist: pl,
      });
    }
    return tiles.slice(0, 6);
  }, [recentTracks, likedTracks.length, playlists, trackMap]);

  const jumpToGenreSearch = (genre: string) => {
    onSearchQueryChange(genre);
    onSearchScopeChange('all');
    onCommitSearchHistory(genre);
    onNavigate({ kind: 'search' });
  };

  const renderTopBar = () => (
    <header
      className="sticky top-0 z-20 px-4 sm:px-8 py-3.5 flex items-center justify-between gap-3"
      style={{
        background:
          theme === 'dark'
            ? 'rgba(10, 14, 12, 0.72)'
            : 'rgba(247, 239, 224, 0.80)',
        backdropFilter: uiTier === 'performance' ? 'none' : 'blur(14px)',
        WebkitBackdropFilter: uiTier === 'performance' ? 'none' : 'blur(14px)',
        borderBottom: '1px solid var(--rx-rim-soft)',
      }}
    >
      <div className="flex items-center gap-2 min-w-0 flex-1">
        <button
          onClick={onOpenMobileMenu}
          className="md:hidden p-2 rounded-xl hover:bg-white/10 cursor-pointer shrink-0"
          style={{ color: 'var(--rx-text)' }}
          aria-label="Open navigation"
        >
          <Menu size={20} />
        </button>

        <div className="hidden sm:flex items-center gap-1.5 shrink-0">
          <button
            onClick={onGoBack}
            disabled={!canGoBack}
            className="w-8 h-8 rounded-full flex items-center justify-center cursor-pointer disabled:opacity-35 transition-colors hover:bg-white/10"
            style={{
              background: 'var(--rx-card)',
              border: '1px solid var(--rx-rim-soft)',
              color: 'var(--rx-text)',
            }}
            aria-label="Go back"
            title="Back"
          >
            <ChevronLeft size={18} />
          </button>
          <button
            onClick={onGoForward}
            disabled={!canGoForward}
            className="w-8 h-8 rounded-full flex items-center justify-center cursor-pointer disabled:opacity-35 transition-colors hover:bg-white/10"
            style={{
              background: 'var(--rx-card)',
              border: '1px solid var(--rx-rim-soft)',
              color: 'var(--rx-text)',
            }}
            aria-label="Go forward"
            title="Forward"
          >
            <ChevronRight size={18} />
          </button>
        </div>

        {view.kind === 'search' ? (
          <div className="relative flex-1 max-w-lg ml-1 flex items-center gap-1.5">
            <SearchBox inputRef={searchInputRef} query={searchQuery} suggestions={suggestions}
              onChange={onSearchQueryChange} onCommit={onCommitSearchHistory} />
            <button
              onClick={handleVoiceSearch}
              title="Voice search"
              aria-label="Voice search"
              className="w-9 h-9 rounded-full flex items-center justify-center shrink-0 cursor-pointer transition-colors"
              style={{
                background: listeningVoice ? 'var(--rx-accent)' : 'var(--rx-card)',
                color: listeningVoice ? 'var(--rx-accent-ink)' : 'var(--rx-text)',
                border: '1px solid var(--rx-rim-soft)',
              }}
            >
              <Mic size={15} />
            </button>
          </div>
        ) : (
          <button
            onClick={() => onNavigate({ kind: 'search' })}
            className="hidden sm:flex items-center gap-2 ml-2 px-4 py-1.5 rounded-full text-xs cursor-pointer transition-colors hover:opacity-90"
            style={{
              background: 'var(--rx-card)',
              border: '1px solid var(--rx-rim-soft)',
              color: 'var(--rx-muted)',
            }}
          >
            <SearchIcon size={13} />
            <span>Search music…</span>
            <kbd className="ml-2 text-[10px] opacity-70 font-mono">Ctrl+K</kbd>
          </button>
        )}
      </div>

      <div className="flex items-center gap-2 shrink-0">
        <button
          onClick={onOpenAudioPipeline}
          className="hidden md:inline-flex items-center gap-1.5 px-3 py-1.5 rounded-full text-xs font-semibold cursor-pointer hover:bg-white/10"
          style={{
            background: 'var(--rx-card)',
            border: '1px solid var(--rx-rim-soft)',
            color: pipeline.spatialAudio || pipeline.bassBoost > 0 || pipeline.crossfadeSec > 0 ? 'var(--rx-accent)' : 'var(--rx-text)',
          }}
          title="Equalizer & Audio Pipeline"
        >
          <SlidersHorizontal size={13} />
          <span>EQ</span>
        </button>

        <button
          onClick={onImportAudio}
          className="hidden sm:inline-flex items-center gap-1.5 px-3.5 py-1.5 rounded-full text-xs font-semibold cursor-pointer transition-opacity hover:opacity-90"
          style={{
            background: 'var(--rx-accent)',
            color: 'var(--rx-accent-ink)',
          }}
        >
          <Upload size={13} />
          <span>Import Audio</span>
        </button>

        <button
          onClick={() => onNavigate({ kind: 'account' })}
          className="w-9 h-9 rounded-full flex items-center justify-center cursor-pointer transition-colors hover:bg-white/10 overflow-hidden"
          style={{
            background: 'var(--rx-card)',
            border: view.kind === 'account' ? '1.5px solid var(--rx-accent)' : '1px solid var(--rx-rim-soft)',
            color: cloudSession ? 'var(--rx-accent)' : 'var(--rx-text)',
          }}
          title={cloudSession ? cloudSession.email : 'REVOLVIX account'}
          aria-label="REVOLVIX account"
        >
          {cloudSession?.avatarUrl ? (
            <img src={cloudSession.avatarUrl} alt="" className="w-full h-full object-cover" />
          ) : (
            <User size={16} />
          )}
        </button>

        <button
          onClick={onToggleTheme}
          className="w-9 h-9 rounded-full flex items-center justify-center cursor-pointer transition-colors hover:bg-white/10"
          style={{
            background: 'var(--rx-card)',
            border: '1px solid var(--rx-rim-soft)',
            color: 'var(--rx-text)',
          }}
          title={theme === 'dark' ? 'Switch to cream light theme' : 'Switch to black dark theme'}
          aria-label="Toggle color theme"
        >
          {theme === 'dark' ? <Sun size={16} /> : <Moon size={16} />}
        </button>
      </div>
    </header>
  );

  const renderPlaylistCard = (pl: Playlist) => {
    const firstTrack = pl.trackIds.map((id) => trackMap.get(id)).find(Boolean);
    const cover = pl.cover || firstTrack?.cover || '/media/coastline-echo.jpg';
    return (
      <div
        key={pl.id}
        onClick={() => onNavigate({ kind: 'playlist', id: pl.id })}
        className="rx-card-hover group p-4 rounded-2xl cursor-pointer flex flex-col"
        style={{
          background: 'var(--rx-card)',
          border: '1px solid var(--rx-rim-soft)',
        }}
      >
        <div className="relative aspect-square mb-3.5 rounded-xl overflow-hidden shadow-md">
          <img src={cover} alt={pl.name} className="w-full h-full object-cover" loading="lazy" />
          <button
            onClick={(e) => {
              e.stopPropagation();
              onPlayPlaylist(pl);
            }}
            aria-label={`Play ${pl.name}`}
            className="absolute bottom-2.5 right-2.5 w-11 h-11 rounded-full flex items-center justify-center shadow-xl opacity-0 translate-y-2 group-hover:opacity-100 group-hover:translate-y-0 transition-all cursor-pointer hover:scale-105"
            style={{ background: 'var(--rx-accent)', color: 'var(--rx-accent-ink)' }}
          >
            <Play size={19} fill="currentColor" className="ml-0.5" />
          </button>
        </div>
        <h3 className="font-bold text-sm truncate" style={{ color: 'var(--rx-text)' }}>
          {pl.name}
        </h3>
        <p className="text-xs line-clamp-2 mt-1" style={{ color: 'var(--rx-muted)' }}>
          {pl.description || `${pl.trackIds.length} songs`}
        </p>
      </div>
    );
  };

  const renderHome = () => (
    <div key="home" className="rx-view-enter px-4 sm:px-8 py-6 space-y-9 max-w-[1400px]">
      <section>
        <h1 className="text-3xl sm:text-4xl font-extrabold tracking-tight mb-4">
          {greetingForHour(new Date().getHours())}
        </h1>

        {/* Genre filter chips */}
        <div className="flex flex-wrap gap-2 mb-5">
          {HOME_GENRES.map((g) => {
            const active = homeGenre === g;
            return (
              <button
                key={g}
                onClick={() => setHomeGenre(g)}
                className="px-3.5 py-1.5 rounded-full text-xs font-semibold cursor-pointer transition-colors"
                style={{
                  background: active ? 'var(--rx-accent)' : 'var(--rx-card)',
                  color: active ? 'var(--rx-accent-ink)' : 'var(--rx-muted)',
                  border: active ? 'none' : '1px solid var(--rx-rim-soft)',
                }}
              >
                {g}
              </button>
            );
          })}
        </div>

        {/* Continue listening checkpoint banner */}
        {latestResume && (
          <div
            onClick={() => onPlayList([latestResume.track], 0, latestResume.cp.positionSec)}
            className="rx-card-hover mb-5 p-3.5 rounded-2xl flex items-center gap-4 cursor-pointer max-w-xl"
            style={{
              background: 'linear-gradient(135deg, rgba(104, 220, 146, 0.16) 0%, var(--rx-card) 100%)',
              border: '1px solid rgba(104, 220, 146, 0.25)',
            }}
          >
            <img
              src={latestResume.track.cover}
              alt={latestResume.track.title}
              className="w-14 h-14 rounded-xl object-cover shrink-0"
            />
            <div className="min-w-0 flex-1">
              <div className="text-[11px] font-bold uppercase tracking-wider" style={{ color: 'var(--rx-accent)' }}>
                Continue listening · {formatTime(latestResume.cp.positionSec)}
              </div>
              <div className="font-bold text-sm truncate">{latestResume.track.title}</div>
              <div className="text-xs truncate" style={{ color: 'var(--rx-muted)' }}>
                {latestResume.track.artist}
              </div>
            </div>
            <span
              className="w-10 h-10 rounded-full flex items-center justify-center shrink-0"
              style={{ background: 'var(--rx-accent)', color: 'var(--rx-accent-ink)' }}
            >
              <Play size={16} fill="currentColor" className="ml-0.5" />
            </span>
          </div>
        )}

        <div className="text-xs font-semibold uppercase tracking-widest mb-3" style={{ color: 'var(--rx-muted)' }}>
          Jump back in
        </div>
        <div className="grid grid-cols-1 sm:grid-cols-2 xl:grid-cols-3 gap-3">
          {jumpBackInTiles.map((tile) => (
            <div
              key={tile.id}
              onClick={() => {
                if (tile.kind === 'liked') onNavigate({ kind: 'liked' });
                else if (tile.kind === 'playlist') onNavigate({ kind: 'playlist', id: tile.playlist.id });
                else onPlayList([tile.track, ...tracks.filter((t) => t.id !== tile.track.id)], 0);
              }}
              className="rx-card-hover group flex items-center gap-3.5 rounded-xl overflow-hidden pr-3 cursor-pointer"
              style={{ background: 'var(--rx-card)', border: '1px solid var(--rx-rim-soft)' }}
            >
              {tile.kind === 'liked' ? (
                <div
                  className="w-16 h-16 flex items-center justify-center shrink-0"
                  style={{
                    background: 'linear-gradient(135deg, #19663a 0%, #68dc92 100%)',
                    color: '#07140c',
                  }}
                >
                  <Heart size={24} fill="currentColor" />
                </div>
              ) : (
                <img src={tile.cover} alt={tile.title} className="w-16 h-16 object-cover shrink-0" />
              )}
              <div className="min-w-0 flex-1">
                <div className="font-bold text-sm truncate">{tile.title}</div>
                <div className="text-xs truncate" style={{ color: 'var(--rx-muted)' }}>
                  {tile.subtitle}
                </div>
              </div>
              <button
                onClick={(e) => {
                  e.stopPropagation();
                  if (tile.kind === 'liked' && likedTracks.length > 0) onPlayList(likedTracks, 0);
                  else if (tile.kind === 'playlist') onPlayPlaylist(tile.playlist);
                  else if (tile.kind === 'track') {
                    onPlayList([tile.track, ...tracks.filter((t) => t.id !== tile.track.id)], 0);
                  }
                }}
                aria-label={`Play ${tile.title}`}
                className="w-10 h-10 rounded-full flex items-center justify-center shrink-0 opacity-0 group-hover:opacity-100 transition-opacity shadow-lg cursor-pointer hover:scale-105"
                style={{ background: 'var(--rx-accent)', color: 'var(--rx-accent-ink)' }}
              >
                <Play size={17} fill="currentColor" className="ml-0.5" />
              </button>
            </div>
          ))}
        </div>
      </section>

      {/* Made For You */}
      <section>
        <div className="flex items-center justify-between mb-4">
          <h2 className="text-xl sm:text-2xl font-bold tracking-tight">Made For You</h2>
          <button
            onClick={() => onNavigate({ kind: 'library', tab: 'playlists' })}
            className="text-xs font-semibold hover:underline cursor-pointer"
            style={{ color: 'var(--rx-muted)' }}
          >
            See all
          </button>
        </div>
        <div className="grid grid-cols-2 sm:grid-cols-3 lg:grid-cols-4 xl:grid-cols-6 gap-4">
          {playlists.slice(0, 6).map(renderPlaylistCard)}
        </div>
      </section>

      {/* Live Trending on Audius */}
      {(trendingLoading || trendingTracks.length > 0) && (
        <section>
          <div className="flex items-center justify-between mb-4">
            <div className="flex items-center gap-2">
              <h2 className="text-xl sm:text-2xl font-bold tracking-tight">Trending Online</h2>
              <span
                className="text-[11px] font-semibold px-2 py-0.5 rounded-full"
                style={{ background: 'rgba(104, 220, 146, 0.14)', color: 'var(--rx-accent)' }}
              >
                Audius Live
              </span>
            </div>
            {trendingLoading && <Loader2 size={15} className="animate-spin opacity-60" />}
          </div>
          {trendingTracks.length > 0 && (
            <div className="grid grid-cols-2 sm:grid-cols-3 lg:grid-cols-5 gap-3.5">
              {trendingTracks.slice(0, 5).map((t, idx) => (
                <div
                  key={t.id}
                  onClick={() => onPlayList(trendingTracks, idx)}
                  className="rx-card-hover group p-3 rounded-2xl cursor-pointer"
                  style={{ background: 'var(--rx-card)', border: '1px solid var(--rx-rim-soft)' }}
                >
                  <div className="relative aspect-square rounded-xl overflow-hidden mb-2.5">
                    <img src={t.cover} alt={t.title} className="w-full h-full object-cover" loading="lazy" />
                    <button
                      onClick={(e) => {
                        e.stopPropagation();
                        onStartRadioFromTrack(t);
                      }}
                      title="Start Song Radio"
                      className="absolute top-2 right-2 p-1.5 rounded-full bg-black/55 text-white opacity-0 group-hover:opacity-100 transition-opacity cursor-pointer"
                    >
                      <Radio size={13} />
                    </button>
                  </div>
                  <div className="text-sm font-bold truncate">{t.title}</div>
                  <div className="text-xs truncate" style={{ color: 'var(--rx-muted)' }}>
                    {t.artist}
                  </div>
                </div>
              ))}
            </div>
          )}
        </section>
      )}

      {/* Popular Songs */}
      <section>
        <div className="flex items-center justify-between mb-4">
          <h2 className="text-xl sm:text-2xl font-bold tracking-tight">
            {homeGenre === 'All' ? 'Popular Songs' : `${homeGenre} Tracks`}
          </h2>
          <button
            onClick={() => onNavigate({ kind: 'library', tab: 'songs' })}
            className="text-xs font-semibold hover:underline cursor-pointer"
            style={{ color: 'var(--rx-muted)' }}
          >
            See all ({tracks.length})
          </button>
        </div>
        <TrackTable
          tracks={homeFilteredTracks.slice(0, 10)}
          currentTrackId={currentTrackId}
          isPlaying={isPlaying}
          likedIds={likedIds}
          checkpoints={checkpoints}
          onPlayTrack={(_, idx) => onPlayList(homeFilteredTracks, idx)}
          onToggleLike={onToggleLike}
          onAddToQueue={onAddToQueue}
          onAddToPlaylist={onOpenAddToPlaylist}
          onOpenMenu={onOpenTrackMenu}
          emptyLabel={`No tracks tagged “${homeGenre}” yet. Try importing local audio or searching online!`}
        />
      </section>

      {/* Browse Moods & Genres */}
      <section className="pb-4">
        <h2 className="text-xl sm:text-2xl font-bold tracking-tight mb-4">
          Browse Moods &amp; Genres
        </h2>
        <div className="grid grid-cols-2 sm:grid-cols-3 lg:grid-cols-6 gap-3">
          {BROWSE_CATEGORIES.map((cat) => (
            <button
              key={cat.name}
              onClick={() => jumpToGenreSearch(cat.name)}
              className="rx-card-hover h-24 rounded-2xl p-4 text-left font-bold text-white shadow-md cursor-pointer flex items-end"
              style={{
                background: `linear-gradient(135deg, ${cat.from} 0%, ${cat.to} 100%)`,
                border: '1px solid rgba(255,255,255,0.12)',
              }}
            >
              <span>{cat.name}</span>
            </button>
          ))}
        </div>
      </section>
    </div>
  );

  const renderSearch = () => {
    const q = searchQuery.trim();
    const scopes: Array<{ id: SearchScope; label: string }> = [
      { id: 'all', label: 'All' },
      { id: 'jiosaavn', label: 'JioSaavn' },
      { id: 'library', label: 'Library' },
      { id: 'playlists', label: 'Playlists' },
    ];
    const moreSources = [
      { id: 'audius', label: 'Audius' },
      { id: 'archive', label: 'Internet Archive' },
      { id: 'musicbrainz', label: 'MusicBrainz' },
      ...(serverConfig && serverVersion ? [{ id: 'server', label: 'Server' }] : []),
    ];
    const selectedSource = moreSources.find(source => source.id === searchScope);
    const showSaavn = searchScope === 'all' || searchScope === 'jiosaavn';
    const saavnResults = catalog.saavn;
    const libraryResults = searchScope === 'all' ? fuzzyTracks.slice(0, 4) : fuzzyTracks;
    const seen = new Set(libraryResults.map(t => t.id));
    const combinedOnline = catalog.results.filter(t => {
      if (seen.has(t.id)) return false;
      seen.add(t.id);
      return true;
    });

    return (
      <div key="search" className="rx-view-enter px-4 sm:px-8 py-6 space-y-6 max-w-[1400px]">
        <div className="flex flex-wrap items-center justify-between gap-3">
          <h1 className="text-2xl sm:text-3xl font-extrabold tracking-tight">Search</h1>
          <div className="flex flex-wrap gap-1.5">
            {scopes.map((scope) => {
              const active = searchScope === scope.id;
              return (
                <button
                  key={scope.id}
                  aria-pressed={active}
                  onClick={() => onSearchScopeChange(scope.id)}
                  className="px-2.5 sm:px-3 py-1.5 rounded-full text-xs font-semibold cursor-pointer transition-colors"
                  style={{
                    background: active ? 'var(--rx-accent)' : 'var(--rx-card)',
                    color: active ? 'var(--rx-accent-ink)' : 'var(--rx-muted)',
                    border: active ? 'none' : '1px solid var(--rx-rim-soft)',
                  }}
                >
                  {scope.label}
                </button>
              );
            })}
            <select aria-label="More sources" value={selectedSource?.id ?? ''}
              onChange={e => onSearchScopeChange(e.target.value as SearchScope)}
              className="cursor-pointer rounded-full px-2 py-1.5 text-xs font-semibold"
              style={{ width: selectedSource ? undefined : '4.25rem',
                background: selectedSource ? 'var(--rx-accent)' : 'var(--rx-card)',
                color: selectedSource ? 'var(--rx-accent-ink)' : 'var(--rx-muted)' }}>
              <option disabled value="">More</option>
              {moreSources.map(source => <option key={source.id} value={source.id}>{source.label}</option>)}
            </select>
          </div>
        </div>
        {onlineError && <p role="status">{onlineError}</p>}

        {!q ? (
          <>
            {searchHistory.length > 0 && (
              <section className="space-y-2.5">
                <div className="flex items-center justify-between">
                  <h2 className="text-sm font-bold" style={{ color: 'var(--rx-muted)' }}>
                    Recent searches
                  </h2>
                  <button
                    onClick={onClearSearchHistory}
                    className="text-xs hover:underline cursor-pointer"
                    style={{ color: 'var(--rx-muted)' }}
                  >
                    Clear all
                  </button>
                </div>
                <div className="flex flex-wrap gap-2">
                  {searchHistory.map((item) => (
                    <div
                      key={item}
                      className="flex items-center gap-1.5 pl-3 pr-1.5 py-1.5 rounded-full text-xs"
                      style={{ background: 'var(--rx-card)', border: '1px solid var(--rx-rim-soft)' }}
                    >
                      <button onClick={() => { onSearchQueryChange(item); onCommitSearchHistory(item); }} className="cursor-pointer hover:underline">
                        {item}
                      </button>
                      <button
                        onClick={() => onRemoveSearchHistory(item)}
                        className="p-0.5 rounded-full hover:bg-white/10 cursor-pointer"
                        style={{ color: 'var(--rx-muted)' }}
                        aria-label={`Remove ${item}`}
                      >
                        <X size={12} />
                      </button>
                    </div>
                  ))}
                </div>
              </section>
            )}

            <section className="space-y-3">
              <h2 className="text-lg font-bold">Browse categories</h2>
              <div className="grid grid-cols-2 sm:grid-cols-3 lg:grid-cols-6 gap-3">
                {BROWSE_CATEGORIES.map((cat) => (
                  <button
                    key={cat.name}
                    onClick={() => jumpToGenreSearch(cat.name)}
                    className="rx-card-hover h-28 rounded-2xl p-4 text-left font-bold text-white shadow-md cursor-pointer flex items-end"
                    style={{
                      background: `linear-gradient(135deg, ${cat.from} 0%, ${cat.to} 100%)`,
                      border: '1px solid rgba(255,255,255,0.12)',
                    }}
                  >
                    <span>{cat.name}</span>
                  </button>
                ))}
              </div>
            </section>
          </>
        ) : (
          <div className="space-y-7">
            {((searchScope === 'all' && libraryResults.length > 0) || searchScope === 'library') && (
              <section className="space-y-3">
                <div className="flex justify-between items-center">
                  <h2 className="text-lg font-bold">In your library ({fuzzyTracks.length})</h2>
                  {fuzzyTracks.length > libraryResults.length &&
                    <button onClick={() => onSearchScopeChange('library')} className="text-sm cursor-pointer hover:underline">See all</button>}
                </div>
                <TrackTable
                  tracks={libraryResults}
                  currentTrackId={currentTrackId}
                  isPlaying={isPlaying}
                  likedIds={likedIds}
                  checkpoints={checkpoints}
                  onPlayTrack={(_, idx) => { onCommitSearchHistory(q); onPlayList(libraryResults, idx); }}
                  onToggleLike={onToggleLike}
                  onAddToQueue={onAddToQueue}
                  onAddToPlaylist={onOpenAddToPlaylist}
                  onOpenMenu={onOpenTrackMenu}
                  emptyLabel={`No local or built-in tracks match “${q}”.`}
                />
              </section>
            )}

            {(searchScope === 'all' || searchScope === 'playlists') &&
              (fuzzyPlaylists.length > 0 || searchScope === 'playlists') && (
                <section className="space-y-3">
                  <h2 className="text-lg font-bold">Playlists ({fuzzyPlaylists.length})</h2>
                  {fuzzyPlaylists.length === 0 ? (
                    <div
                      className="rounded-2xl p-8 text-sm text-center"
                      style={{
                        background: 'var(--rx-card)',
                        border: '1px solid var(--rx-rim-soft)',
                        color: 'var(--rx-muted)',
                      }}
                    >
                      No playlists match “{q}”.
                    </div>
                  ) : (
                    <div className="grid grid-cols-2 sm:grid-cols-3 lg:grid-cols-4 xl:grid-cols-6 gap-4">
                      {fuzzyPlaylists.map(renderPlaylistCard)}
                    </div>
                  )}
                </section>
              )}

            {searchScope !== 'library' && searchScope !== 'playlists' && (
              <section className="space-y-3 pb-4">
                <div className="flex items-center justify-between flex-wrap gap-2">
                  <div className="flex items-center gap-2">
                    <h2 className="text-lg font-bold">
                      {selectedSource?.label ?? (searchScope === 'jiosaavn' ? 'JioSaavn' : 'Online results')}
                    </h2>
                    <span
                      className="text-[11px] px-2 py-0.5 rounded-full"
                      style={{ background: 'rgba(104, 220, 146, 0.14)', color: 'var(--rx-accent)' }}
                    >
                      {combinedOnline.length}
                    </span>
                    {onlineLoading && <Loader2 size={14} aria-label="Searching" className="animate-spin" />}
                  </div>
                  {showSaavn && q.length >= 2 && (
                    <button className="text-xs font-semibold cursor-pointer hover:underline"
                      style={{ color: 'var(--rx-accent)' }}
                      onClick={() => { onCommitSearchHistory(q); props.onFindBackup(q); }}>Try YouTube or SoundCloud</button>
                  )}
                </div>

                {q.length < 2 ? (
                  <p className="text-sm" style={{ color: 'var(--rx-muted)' }}>Type one more character to search online.</p>
                ) : showSaavn && saavnResults?.length === 0 && (
                  <p className="text-sm" style={{ color: 'var(--rx-muted)' }} role="status">
                    {catalog.saavnFailed ? 'JioSaavn is unavailable.' : 'No playable JioSaavn matches.'}
                  </p>
                )}
                {combinedOnline.length > 0 ? (
                  <TrackTable
                    tracks={combinedOnline}
                    currentTrackId={currentTrackId}
                    isPlaying={isPlaying}
                    likedIds={likedIds}
                    onPlayTrack={(track) => {
                      onCommitSearchHistory(q);
                      if (track.metadataOnly) {
                        onOpenTrackMenu(track);
                      } else {
                        const playable = combinedOnline.filter((t) => !t.metadataOnly);
                        const pIdx = playable.findIndex((t) => t.id === track.id);
                        onPlayList(playable, Math.max(0, pIdx));
                      }
                    }}
                    onToggleLike={onToggleLike}
                    onAddToQueue={onAddToQueue}
                    onAddToPlaylist={onOpenAddToPlaylist}
                    onOpenMenu={onOpenTrackMenu}
                  />
                ) : !onlineLoading && !showSaavn && q.length >= 2 && (
                  <p className="text-sm" style={{ color: 'var(--rx-muted)' }}>No matches for “{q}”.</p>
                )}
              </section>
            )}
          </div>
        )}
      </div>
    );
  };

  const renderLibrary = (tab: LibraryTab = 'playlists') => (
    <div key={`lib-${tab}`} className="rx-view-enter px-4 sm:px-8 py-6 space-y-6 max-w-[1400px]">
      <div className="flex flex-wrap items-center justify-between gap-3">
        <h1 className="text-2xl sm:text-3xl font-extrabold tracking-tight">Your Library</h1>
        <div className="flex flex-wrap items-center gap-2">
          <button
            onClick={onCreatePlaylist}
            className="inline-flex items-center gap-1.5 px-4 py-2 rounded-full text-xs font-bold cursor-pointer hover:opacity-90"
            style={{ background: 'var(--rx-accent)', color: 'var(--rx-accent-ink)' }}
          >
            <Plus size={14} />
            New Playlist
          </button>
          <button
            onClick={onImportAudio}
            className="inline-flex items-center gap-1.5 px-3.5 py-2 rounded-full text-xs font-semibold cursor-pointer hover:bg-white/10"
            style={{ background: 'var(--rx-card)', border: '1px solid var(--rx-rim)' }}
          >
            <Upload size={14} />
            Files
          </button>
          <button
            onClick={onImportFolder}
            className="inline-flex items-center gap-1.5 px-3.5 py-2 rounded-full text-xs font-semibold cursor-pointer hover:bg-white/10"
            style={{ background: 'var(--rx-card)', border: '1px solid var(--rx-rim)' }}
          >
            <FolderOpen size={14} />
            Folder
          </button>
          <button
            onClick={onImportPlaylistFile}
            className="inline-flex items-center gap-1.5 px-3.5 py-2 rounded-full text-xs font-semibold cursor-pointer hover:bg-white/10"
            style={{ background: 'var(--rx-card)', border: '1px solid var(--rx-rim)' }}
          >
            <FileUp size={14} />
            Import M3U/JSON
          </button>
        </div>
      </div>

      <div className="flex flex-wrap gap-2">
        {(
          [
            ['playlists', `Playlists (${playlists.length})`],
            ['songs', `Songs (${tracks.length})`],
            ['albums', `Albums (${albums.length})`],
            ['artists', `Artists (${artists.length})`],
            ['recent', `Recently Played (${recentTracks.length})`],
            ...(serverVersion ? [['server', `Server (${serverPlaylists.length})`]] : []),
          ] as Array<[LibraryTab, string]>
        ).map(([id, label]) => {
          const active = tab === id;
          return (
            <button
              key={id}
              onClick={() => onNavigate({ kind: 'library', tab: id })}
              className="px-4 py-1.5 rounded-full text-xs font-semibold cursor-pointer transition-colors"
              style={{
                background: active ? 'var(--rx-accent)' : 'var(--rx-card)',
                color: active ? 'var(--rx-accent-ink)' : 'var(--rx-muted)',
                border: active ? 'none' : '1px solid var(--rx-rim-soft)',
              }}
            >
              {label}
            </button>
          );
        })}
      </div>

      {tab === 'playlists' && (
        <div className="grid grid-cols-2 sm:grid-cols-3 lg:grid-cols-4 xl:grid-cols-6 gap-4">
          <button
            onClick={onCreatePlaylist}
            className="rx-card-hover p-4 rounded-2xl flex flex-col items-center justify-center gap-2 cursor-pointer min-h-[200px]"
            style={{
              background: 'var(--rx-card)',
              border: '1px dashed var(--rx-rim)',
              color: 'var(--rx-muted)',
            }}
          >
            <span
              className="w-12 h-12 rounded-full flex items-center justify-center"
              style={{ background: 'rgba(104, 220, 146, 0.14)', color: 'var(--rx-accent)' }}
            >
              <Plus size={22} />
            </span>
            <span className="text-sm font-semibold" style={{ color: 'var(--rx-text)' }}>
              Create Playlist
            </span>
          </button>
          {playlists.map(renderPlaylistCard)}
        </div>
      )}

      {tab === 'songs' && (
        <TrackTable
          tracks={tracks}
          currentTrackId={currentTrackId}
          isPlaying={isPlaying}
          likedIds={likedIds}
          checkpoints={checkpoints}
          onPlayTrack={(_, idx) => onPlayList(tracks, idx)}
          onToggleLike={onToggleLike}
          onAddToQueue={onAddToQueue}
          onAddToPlaylist={onOpenAddToPlaylist}
          onOpenMenu={onOpenTrackMenu}
        />
      )}

      {tab === 'albums' && (
        <div className="grid grid-cols-2 sm:grid-cols-3 lg:grid-cols-4 xl:grid-cols-6 gap-4">
          {albums.map((alb) => (
            <div
              key={alb.name}
              onClick={() => onNavigate({ kind: 'album', name: alb.name })}
              className="rx-card-hover group p-4 rounded-2xl cursor-pointer"
              style={{ background: 'var(--rx-card)', border: '1px solid var(--rx-rim-soft)' }}
            >
              <div className="relative aspect-square rounded-xl overflow-hidden mb-3">
                <img src={alb.cover} alt={alb.name} className="w-full h-full object-cover" loading="lazy" />
                <button
                  onClick={(e) => {
                    e.stopPropagation();
                    onPlayList(alb.tracks, 0);
                  }}
                  aria-label={`Play ${alb.name}`}
                  className="absolute bottom-2 right-2 w-10 h-10 rounded-full flex items-center justify-center opacity-0 group-hover:opacity-100 transition-opacity shadow-lg cursor-pointer"
                  style={{ background: 'var(--rx-accent)', color: 'var(--rx-accent-ink)' }}
                >
                  <Play size={16} fill="currentColor" className="ml-0.5" />
                </button>
              </div>
              <div className="text-sm font-bold truncate">{alb.name}</div>
              <div className="text-xs truncate mt-0.5" style={{ color: 'var(--rx-muted)' }}>
                {alb.artist} · {alb.tracks.length} songs
              </div>
            </div>
          ))}
        </div>
      )}

      {tab === 'artists' && (
        <div className="grid grid-cols-2 sm:grid-cols-3 lg:grid-cols-4 xl:grid-cols-6 gap-4">
          {artists.map((art) => (
            <div
              key={art.name}
              onClick={() => onNavigate({ kind: 'artist', name: art.name })}
              className="rx-card-hover group p-4 rounded-2xl cursor-pointer text-center"
              style={{ background: 'var(--rx-card)', border: '1px solid var(--rx-rim-soft)' }}
            >
              <div className="relative aspect-square rounded-full overflow-hidden mb-3 mx-auto">
                <img src={art.cover} alt={art.name} className="w-full h-full object-cover" loading="lazy" />
                <button
                  onClick={(e) => {
                    e.stopPropagation();
                    onPlayList(art.tracks, 0);
                  }}
                  aria-label={`Play ${art.name}`}
                  className="absolute bottom-2 right-2 w-10 h-10 rounded-full flex items-center justify-center opacity-0 group-hover:opacity-100 transition-opacity shadow-lg cursor-pointer"
                  style={{ background: 'var(--rx-accent)', color: 'var(--rx-accent-ink)' }}
                >
                  <Play size={16} fill="currentColor" className="ml-0.5" />
                </button>
              </div>
              <div className="text-sm font-bold truncate">{art.name}</div>
              <div className="text-xs mt-0.5" style={{ color: 'var(--rx-muted)' }}>
                {art.tracks.length} songs
              </div>
            </div>
          ))}
        </div>
      )}

      {tab === 'recent' && (
        <div className="space-y-3">
          {recentTracks.length > 0 && (
            <div className="flex justify-end">
              <button
                onClick={onClearRecent}
                className="text-xs hover:underline cursor-pointer"
                style={{ color: 'var(--rx-muted)' }}
              >
                Clear history
              </button>
            </div>
          )}
          <TrackTable
            tracks={recentTracks}
            currentTrackId={currentTrackId}
            isPlaying={isPlaying}
            likedIds={likedIds}
            checkpoints={checkpoints}
            onPlayTrack={(_, idx) => onPlayList(recentTracks, idx)}
            onToggleLike={onToggleLike}
            onAddToQueue={onAddToQueue}
            onAddToPlaylist={onOpenAddToPlaylist}
            onOpenMenu={onOpenTrackMenu}
            emptyLabel="Tracks you play will show up here."
          />
        </div>
      )}

      {tab === 'server' && (
        <div className="space-y-4">
          <div className="flex items-center gap-2 text-xs" style={{ color: 'var(--rx-muted)' }}>
            <Server size={14} style={{ color: 'var(--rx-accent)' }} />
            <span>Synced from {serverConfig?.origin}</span>
          </div>
          {serverPlaylists.length === 0 ? (
            <div
              className="rounded-2xl p-8 text-center text-sm"
              style={{ background: 'var(--rx-card)', border: '1px solid var(--rx-rim-soft)', color: 'var(--rx-muted)' }}
            >
              No server playlists loaded yet. Click “Sync playlists” in Settings → OpenSubsonic Media Server.
            </div>
          ) : (
            <div className="grid grid-cols-2 sm:grid-cols-3 lg:grid-cols-4 xl:grid-cols-6 gap-4">
              {serverPlaylists.map(renderPlaylistCard)}
            </div>
          )}
        </div>
      )}
    </div>
  );

  const renderLiked = () => {
    const totalSec = likedTracks.reduce((sum, t) => sum + t.duration, 0);
    return (
      <div key="liked" className="rx-view-enter px-4 sm:px-8 py-6 space-y-6 max-w-[1400px]">
        <div
          className="rounded-3xl p-6 sm:p-8 flex flex-col sm:flex-row sm:items-end gap-6"
          style={{
            background: 'linear-gradient(135deg, #19663a 0%, #0d2b1c 65%, #121518 100%)',
            border: '1px solid rgba(104, 220, 146, 0.25)',
          }}
        >
          <div
            className="w-28 h-28 sm:w-40 sm:h-40 rounded-2xl flex items-center justify-center shrink-0 shadow-2xl"
            style={{ background: 'linear-gradient(135deg, #68dc92 0%, #19663a 100%)', color: '#07140c' }}
          >
            <Heart size={56} fill="currentColor" />
          </div>
          <div className="text-white space-y-2 min-w-0">
            <div className="text-xs uppercase tracking-[0.2em] font-semibold opacity-80">Collection</div>
            <h1 className="text-3xl sm:text-5xl font-extrabold tracking-tight">Liked Songs</h1>
            <div className="text-sm opacity-80">
              {likedTracks.length} {likedTracks.length === 1 ? 'song' : 'songs'} · {formatTotalDuration(totalSec)}
            </div>
          </div>
        </div>

        <div className="flex flex-wrap items-center gap-3">
          <button
            onClick={() => likedTracks.length > 0 && onPlayList(likedTracks, 0)}
            disabled={likedTracks.length === 0}
            className="inline-flex items-center gap-2 px-6 py-2.5 rounded-full text-sm font-bold cursor-pointer disabled:opacity-40"
            style={{ background: 'var(--rx-accent)', color: 'var(--rx-accent-ink)' }}
          >
            <Play size={16} fill="currentColor" />
            Play
          </button>
          <button
            onClick={() => {
              if (likedTracks.length === 0) return;
              onPlayList([...likedTracks].sort(() => Math.random() - 0.5), 0);
            }}
            disabled={likedTracks.length === 0}
            className="inline-flex items-center gap-2 px-5 py-2.5 rounded-full text-sm font-semibold cursor-pointer disabled:opacity-40 hover:bg-white/10"
            style={{ background: 'var(--rx-card)', border: '1px solid var(--rx-rim)' }}
          >
            <Shuffle size={15} />
            Shuffle
          </button>
        </div>

        <TrackTable
          tracks={likedTracks}
          currentTrackId={currentTrackId}
          isPlaying={isPlaying}
          likedIds={likedIds}
          checkpoints={checkpoints}
          onPlayTrack={(_, idx) => onPlayList(likedTracks, idx)}
          onToggleLike={onToggleLike}
          onAddToQueue={onAddToQueue}
          onAddToPlaylist={onOpenAddToPlaylist}
          onOpenMenu={onOpenTrackMenu}
          emptyLabel="Tap the heart icon on any song to save it here."
        />
      </div>
    );
  };

  const renderPlaylist = (id: string) => {
    const pl = playlists.find((p) => p.id === id) ?? serverPlaylists.find((p) => p.id === id);
    if (!pl) {
      return (
        <div className="p-8 text-center space-y-4">
          <p style={{ color: 'var(--rx-muted)' }}>This playlist no longer exists.</p>
          <button
            onClick={() => onNavigate({ kind: 'library', tab: 'playlists' })}
            className="px-4 py-2 rounded-full text-sm font-semibold cursor-pointer"
            style={{ background: 'var(--rx-accent)', color: 'var(--rx-accent-ink)' }}
          >
            Back to Library
          </button>
        </div>
      );
    }

    const isReadonlyServer = pl.source === 'server';
    const plTracks = pl.trackIds.map((tid) => trackMap.get(tid)).filter((t): t is Track => Boolean(t));
    const totalSec = plTracks.reduce((sum, t) => sum + t.duration, 0);
    const cover = pl.cover || plTracks[0]?.cover || '/media/coastline-echo.jpg';

    return (
      <div key={`pl-${pl.id}`} className="rx-view-enter px-4 sm:px-8 py-6 space-y-6 max-w-[1400px]">
        <button
          onClick={() =>
            onNavigate({ kind: 'library', tab: isReadonlyServer ? 'server' : 'playlists' })
          }
          className="inline-flex items-center gap-1.5 text-xs font-semibold hover:underline cursor-pointer"
          style={{ color: 'var(--rx-muted)' }}
        >
          <ArrowLeft size={14} />
          Back to playlists
        </button>

        <div
          className="rounded-3xl p-6 sm:p-8 flex flex-col sm:flex-row sm:items-end gap-6"
          style={{
            background:
              theme === 'dark'
                ? 'linear-gradient(135deg, var(--rx-hero-top) 0%, var(--rx-hero-mid) 100%)'
                : 'linear-gradient(135deg, #dfece0 0%, #f0e8d4 100%)',
            border: '1px solid var(--rx-rim-soft)',
          }}
        >
          <img src={cover} alt={pl.name} className="w-32 h-32 sm:w-44 sm:h-44 rounded-2xl object-cover shadow-2xl shrink-0" />
          <div className="space-y-2 min-w-0">
            <div className="text-xs uppercase tracking-[0.2em] font-semibold" style={{ color: 'var(--rx-accent)' }}>
              {pl.source === 'spotify' ? 'Imported from Spotify' : pl.source === 'server' ? 'Server Playlist' : 'Playlist'}
            </div>
            <h1 className="text-3xl sm:text-5xl font-extrabold tracking-tight break-words">{pl.name}</h1>
            {pl.description && (
              <p className="text-sm max-w-2xl" style={{ color: 'var(--rx-muted)' }}>
                {pl.description}
              </p>
            )}
            <div className="text-xs flex items-center gap-2 pt-1" style={{ color: 'var(--rx-muted)' }}>
              <span>{plTracks.length} songs</span>
              <span>·</span>
              <span className="inline-flex items-center gap-1">
                <Clock size={12} />
                {formatTotalDuration(totalSec)}
              </span>
            </div>
          </div>
        </div>

        <div className="flex flex-wrap items-center gap-2.5">
          <button
            onClick={() => onPlayPlaylist(pl, false)}
            disabled={plTracks.length === 0}
            className="inline-flex items-center gap-2 px-6 py-2.5 rounded-full text-sm font-bold cursor-pointer disabled:opacity-40"
            style={{ background: 'var(--rx-accent)', color: 'var(--rx-accent-ink)' }}
          >
            <Play size={16} fill="currentColor" />
            Play
          </button>
          <button
            onClick={() => onPlayPlaylist(pl, true)}
            disabled={plTracks.length === 0}
            className="inline-flex items-center gap-2 px-4 py-2.5 rounded-full text-sm font-semibold cursor-pointer disabled:opacity-40 hover:bg-white/10"
            style={{ background: 'var(--rx-card)', border: '1px solid var(--rx-rim)' }}
          >
            <Shuffle size={15} />
            Shuffle
          </button>
          <button
            onClick={() => exportPlaylistM3u8(pl, tracks)}
            disabled={plTracks.length === 0}
            className="inline-flex items-center gap-1.5 px-4 py-2.5 rounded-full text-sm font-semibold cursor-pointer disabled:opacity-40 hover:bg-white/10"
            style={{ background: 'var(--rx-card)', border: '1px solid var(--rx-rim)' }}
          >
            <Download size={14} />
            Export M3U8
          </button>
          {!isReadonlyServer && (
            <>
              <button
                onClick={() => onOpenAddTracksModal(pl)}
                className="inline-flex items-center gap-1.5 px-4 py-2.5 rounded-full text-sm font-semibold cursor-pointer hover:bg-white/10"
                style={{ background: 'var(--rx-card)', border: '1px solid var(--rx-rim)' }}
              >
                <Plus size={15} />
                Add tracks
              </button>
              <button
                onClick={() => onRenamePlaylist(pl)}
                className="inline-flex items-center gap-1.5 px-4 py-2.5 rounded-full text-sm font-semibold cursor-pointer hover:bg-white/10"
                style={{ background: 'var(--rx-card)', border: '1px solid var(--rx-rim)' }}
              >
                <Pencil size={14} />
                Rename
              </button>
              {confirmDeleteId === pl.id ? (
                <div className="inline-flex items-center gap-2 ml-1">
                  <span className="text-xs font-medium text-red-400">Delete playlist?</span>
                  <button
                    onClick={() => {
                      onDeletePlaylist(pl.id);
                      setConfirmDeleteId(null);
                    }}
                    className="px-3 py-1.5 rounded-full text-xs font-bold bg-red-500 text-white cursor-pointer"
                  >
                    Confirm
                  </button>
                  <button
                    onClick={() => setConfirmDeleteId(null)}
                    className="px-3 py-1.5 rounded-full text-xs cursor-pointer"
                    style={{ color: 'var(--rx-muted)' }}
                  >
                    Cancel
                  </button>
                </div>
              ) : (
                <button
                  onClick={() => setConfirmDeleteId(pl.id)}
                  className="inline-flex items-center gap-1.5 px-4 py-2.5 rounded-full text-sm font-semibold cursor-pointer hover:bg-red-500/15 text-red-400"
                  style={{ background: 'var(--rx-card)', border: '1px solid var(--rx-rim)' }}
                >
                  <Trash2 size={14} />
                  Delete
                </button>
              )}
            </>
          )}
        </div>

        <TrackTable
          tracks={plTracks}
          currentTrackId={currentTrackId}
          isPlaying={isPlaying}
          likedIds={likedIds}
          checkpoints={checkpoints}
          onPlayTrack={(_, idx) => onPlayList(plTracks, idx)}
          onToggleLike={onToggleLike}
          onAddToQueue={onAddToQueue}
          onAddToPlaylist={onOpenAddToPlaylist}
          onOpenMenu={onOpenTrackMenu}
          onMoveItem={!isReadonlyServer ? (idx, delta) => onMovePlaylistTrack(pl.id, idx, delta) : undefined}
          onRemoveFromList={!isReadonlyServer ? (idx) => onRemovePlaylistTrack(pl.id, idx) : undefined}
          emptyLabel="This playlist is empty. Click “Add tracks” above to fill it."
        />
      </div>
    );
  };

  const renderCollection = (kind: 'album' | 'artist', name: string) => {
    const items =
      kind === 'album'
        ? tracks.filter((t) => (t.album || 'Single') === name)
        : tracks.filter((t) => (t.artist || 'Unknown Artist') === name);
    const cover = items[0]?.cover || '/media/coastline-echo.jpg';
    const totalSec = items.reduce((sum, t) => sum + t.duration, 0);

    return (
      <div key={`${kind}-${name}`} className="rx-view-enter px-4 sm:px-8 py-6 space-y-6 max-w-[1400px]">
        <button
          onClick={() => onNavigate({ kind: 'library', tab: kind === 'album' ? 'albums' : 'artists' })}
          className="inline-flex items-center gap-1.5 text-xs font-semibold hover:underline cursor-pointer"
          style={{ color: 'var(--rx-muted)' }}
        >
          <ArrowLeft size={14} />
          Back to {kind === 'album' ? 'albums' : 'artists'}
        </button>

        <div
          className="rounded-3xl p-6 sm:p-8 flex flex-col sm:flex-row sm:items-end gap-6"
          style={{
            background:
              theme === 'dark'
                ? 'linear-gradient(135deg, var(--rx-hero-top) 0%, var(--rx-hero-mid) 100%)'
                : 'linear-gradient(135deg, #dfece0 0%, #f0e8d4 100%)',
            border: '1px solid var(--rx-rim-soft)',
          }}
        >
          <img
            src={cover}
            alt={name}
            className={`w-32 h-32 sm:w-44 sm:h-44 object-cover shadow-2xl shrink-0 ${
              kind === 'artist' ? 'rounded-full' : 'rounded-2xl'
            }`}
          />
          <div className="space-y-2 min-w-0">
            <div className="text-xs uppercase tracking-[0.2em] font-semibold inline-flex items-center gap-1.5" style={{ color: 'var(--rx-accent)' }}>
              {kind === 'album' ? <Disc3 size={13} /> : <User size={13} />}
              {kind}
            </div>
            <h1 className="text-3xl sm:text-5xl font-extrabold tracking-tight">{name}</h1>
            <div className="text-xs" style={{ color: 'var(--rx-muted)' }}>
              {items.length} songs · {formatTotalDuration(totalSec)}
            </div>
          </div>
        </div>

        <div className="flex items-center gap-3">
          <button
            onClick={() => items.length > 0 && onPlayList(items, 0)}
            disabled={items.length === 0}
            className="inline-flex items-center gap-2 px-6 py-2.5 rounded-full text-sm font-bold cursor-pointer disabled:opacity-40"
            style={{ background: 'var(--rx-accent)', color: 'var(--rx-accent-ink)' }}
          >
            <Play size={16} fill="currentColor" />
            Play
          </button>
          <button
            onClick={() => {
              if (items.length === 0) return;
              onPlayList([...items].sort(() => Math.random() - 0.5), 0);
            }}
            disabled={items.length === 0}
            className="inline-flex items-center gap-2 px-5 py-2.5 rounded-full text-sm font-semibold cursor-pointer disabled:opacity-40 hover:bg-white/10"
            style={{ background: 'var(--rx-card)', border: '1px solid var(--rx-rim)' }}
          >
            <Shuffle size={15} />
            Shuffle
          </button>
        </div>

        <TrackTable
          tracks={items}
          currentTrackId={currentTrackId}
          isPlaying={isPlaying}
          likedIds={likedIds}
          checkpoints={checkpoints}
          onPlayTrack={(_, idx) => onPlayList(items, idx)}
          onToggleLike={onToggleLike}
          onAddToQueue={onAddToQueue}
          onAddToPlaylist={onOpenAddToPlaylist}
          onOpenMenu={onOpenTrackMenu}
        />
      </div>
    );
  };

  const renderSettings = () => (
    <div key="settings" className="rx-view-enter px-4 sm:px-8 py-6 space-y-6 max-w-4xl pb-12">
      <div className="flex items-center justify-between gap-4">
        <div>
          <h1 className="text-2xl sm:text-3xl font-extrabold tracking-tight">Settings</h1>
          <p className="text-sm mt-1" style={{ color: 'var(--rx-muted)' }}>
            Configure account sync, audio DSP, media servers, playlists, and visual quality.
          </p>
        </div>
        <Logo size={44} withWordmark={false} />
      </div>

      {/* Cloud Account row (opens simple REVOLVIX account view, like mobile/Windows) */}
      <button
        onClick={() => onNavigate({ kind: 'account' })}
        className="w-full rounded-2xl p-5 flex items-center justify-between gap-4 text-left cursor-pointer hover:opacity-90 transition-opacity"
        style={{ background: 'var(--rx-card)', border: '1px solid var(--rx-rim-soft)' }}
      >
        <div className="flex items-center gap-3 min-w-0">
          {cloudSession?.avatarUrl ? (
            <img src={cloudSession.avatarUrl} alt="" className="w-10 h-10 rounded-full object-cover shrink-0" />
          ) : (
            <div
              className="w-10 h-10 rounded-full flex items-center justify-center shrink-0"
              style={{ background: 'rgba(104, 220, 146, 0.16)', color: 'var(--rx-accent)' }}
            >
              <User size={18} />
            </div>
          )}
          <div className="min-w-0">
            <div className="font-bold text-base">REVOLVIX account</div>
            <div className="text-xs truncate" style={{ color: 'var(--rx-muted)' }}>
              {cloudSession ? cloudSession.email : 'Sign in or create an account to sync across devices'}
            </div>
          </div>
        </div>
        <ChevronRight size={18} style={{ color: 'var(--rx-muted)' }} className="shrink-0" />
      </button>

      {/* Audio Pipeline & EQ */}
      <section
        className="rounded-2xl p-5 flex flex-wrap items-center justify-between gap-4"
        style={{ background: 'var(--rx-card)', border: '1px solid var(--rx-rim-soft)' }}
      >
        <div>
          <h2 className="font-bold text-base flex items-center gap-2">
            <SlidersHorizontal size={18} style={{ color: 'var(--rx-accent)' }} />
            Audio Pipeline &amp; 5-Band Equalizer
          </h2>
          <p className="text-xs mt-1" style={{ color: 'var(--rx-muted)' }}>
            Preset: {EQ_PRESETS[pipeline.eqPreset].label} · Bass +{pipeline.bassBoost} dB · Spatial:{' '}
            {pipeline.spatialAudio ? 'On' : 'Off'} · AutoMix:{' '}
            {pipeline.crossfadeSec > 0 ? `${pipeline.crossfadeSec}s` : 'Off'} · Skip Silence:{' '}
            {pipeline.skipSilence ? 'On' : 'Off'} · Radio Autoplay:{' '}
            {pipeline.songRadioAutoplay ? 'On' : 'Off'}
          </p>
        </div>
        <button
          onClick={onOpenAudioPipeline}
          className="px-4 py-2 rounded-full text-xs font-bold cursor-pointer"
          style={{ background: 'var(--rx-accent)', color: 'var(--rx-accent-ink)' }}
        >
          Open Equalizer &amp; DSP
        </button>
      </section>

      {/* OpenSubsonic / Navidrome */}
      <ServerPanel
        config={serverConfig}
        connectedVersion={serverVersion}
        onConnect={onServerConnect}
        onSyncPlaylists={onServerSyncPlaylists}
        onDisconnect={onServerDisconnect}
      />

      {/* Spotify Playlist Import */}
      <SpotifyPanel
        token={spotifyToken}
        onTokenCleared={onSpotifyTokenCleared}
        onImportPlaylist={onSpotifyImportPlaylist}
      />

      {/* Theme */}
      <section
        className="rounded-2xl p-5 flex items-center justify-between gap-4"
        style={{ background: 'var(--rx-card)', border: '1px solid var(--rx-rim-soft)' }}
      >
        <div>
          <h2 className="font-bold text-base">Color Theme</h2>
          <p className="text-xs mt-0.5" style={{ color: 'var(--rx-muted)' }}>
            {theme === 'dark' ? 'Black & emerald green (OLED dark)' : 'Cream & deep forest green (light)'}
          </p>
        </div>
        <button
          role="switch"
          aria-checked={theme === 'light'}
          data-checked={theme === 'light'}
          onClick={onToggleTheme}
          className="rx-toggle"
          style={{ background: theme === 'light' ? 'var(--rx-accent)' : 'var(--rx-elevated)' }}
        >
          <span className="rx-toggle-thumb" />
        </button>
      </section>

      {/* UI Quality Tiers */}
      <section
        className="rounded-2xl p-5 space-y-4"
        style={{ background: 'var(--rx-card)', border: '1px solid var(--rx-rim-soft)' }}
      >
        <div>
          <h2 className="font-bold text-base">Visual Quality Tier</h2>
          <p className="text-xs mt-0.5" style={{ color: 'var(--rx-muted)' }}>
            Pick the balance of liquid glass effects and performance for your device.
          </p>
        </div>
        <div className="grid grid-cols-1 sm:grid-cols-3 gap-3">
          {TIER_INFO.map((tier) => {
            const active = uiTier === tier.id;
            return (
              <button
                key={tier.id}
                onClick={() => onUiTierChange(tier.id)}
                className="text-left p-4 rounded-2xl cursor-pointer transition-colors"
                style={{
                  background: active ? 'rgba(104, 220, 146, 0.14)' : 'var(--rx-elevated)',
                  border: active ? '1.5px solid var(--rx-accent)' : '1px solid var(--rx-rim-soft)',
                }}
              >
                <div className="flex items-center justify-between mb-1">
                  <span className="font-bold text-sm">{tier.title}</span>
                  {active && <span className="w-2.5 h-2.5 rounded-full" style={{ background: 'var(--rx-accent)' }} />}
                </div>
                <div className="text-xs font-medium" style={{ color: active ? 'var(--rx-accent)' : 'var(--rx-text)' }}>
                  {tier.subtitle}
                </div>
                <p className="text-[11px] mt-1.5 leading-relaxed" style={{ color: 'var(--rx-muted)' }}>
                  {tier.detail}
                </p>
              </button>
            );
          })}
        </div>

        <div className="pt-4 flex items-center justify-between gap-4" style={{ borderTop: '1px solid var(--rx-rim-soft)' }}>
          <div>
            <div className="font-semibold text-sm">Reduce Motion</div>
            <div className="text-xs" style={{ color: 'var(--rx-muted)' }}>
              Disable transitions and bouncing indicators.
            </div>
          </div>
          <button
            role="switch"
            aria-checked={reduceMotion}
            data-checked={reduceMotion}
            onClick={onToggleReduceMotion}
            className="rx-toggle"
            style={{ background: reduceMotion ? 'var(--rx-accent)' : 'var(--rx-elevated)' }}
          >
            <span className="rx-toggle-thumb" />
          </button>
        </div>
      </section>

      {/* Library & Data */}
      <section
        className="rounded-2xl p-5 space-y-4"
        style={{ background: 'var(--rx-card)', border: '1px solid var(--rx-rim-soft)' }}
      >
        <div>
          <h2 className="font-bold text-base">Library &amp; Persistent Local Vault</h2>
          <p className="text-xs mt-0.5" style={{ color: 'var(--rx-muted)' }}>
            Imported local files are stored in IndexedDB with SHA-256 fingerprints so they persist
            across browser reloads and match cross-device checkpoints.
          </p>
        </div>
        <div className="flex flex-wrap items-center gap-2.5">
          <button
            onClick={onImportAudio}
            className="inline-flex items-center gap-2 px-4 py-2 rounded-xl text-xs font-bold cursor-pointer"
            style={{ background: 'var(--rx-accent)', color: 'var(--rx-accent-ink)' }}
          >
            <Upload size={14} />
            Import Files
          </button>
          <button
            onClick={onImportFolder}
            className="inline-flex items-center gap-2 px-4 py-2 rounded-xl text-xs font-semibold cursor-pointer hover:bg-white/10"
            style={{ background: 'var(--rx-elevated)', border: '1px solid var(--rx-rim)' }}
          >
            <FolderOpen size={14} />
            Import Folder
          </button>
          <button
            onClick={onImportPlaylistFile}
            className="inline-flex items-center gap-2 px-4 py-2 rounded-xl text-xs font-semibold cursor-pointer hover:bg-white/10"
            style={{ background: 'var(--rx-elevated)', border: '1px solid var(--rx-rim)' }}
          >
            <FileUp size={14} />
            Import M3U / JSON
          </button>
          <button
            onClick={onExportLibrary}
            className="inline-flex items-center gap-2 px-4 py-2 rounded-xl text-xs font-semibold cursor-pointer hover:bg-white/10"
            style={{ background: 'var(--rx-elevated)', border: '1px solid var(--rx-rim)' }}
          >
            <Download size={14} />
            Export JSON Backup
          </button>
          {confirmReset ? (
            <div className="inline-flex items-center gap-2">
              <span className="text-xs text-red-400">Reset all playlists &amp; likes?</span>
              <button
                onClick={() => {
                  onResetDemoData();
                  setConfirmReset(false);
                }}
                className="px-3 py-1.5 rounded-xl text-xs font-bold bg-red-500 text-white cursor-pointer"
              >
                Reset
              </button>
              <button
                onClick={() => setConfirmReset(false)}
                className="px-3 py-1.5 rounded-xl text-xs cursor-pointer"
                style={{ color: 'var(--rx-muted)' }}
              >
                Cancel
              </button>
            </div>
          ) : (
            <button
              onClick={() => setConfirmReset(true)}
              className="inline-flex items-center gap-2 px-4 py-2 rounded-xl text-xs font-semibold cursor-pointer hover:bg-red-500/15 text-red-400"
              style={{ background: 'var(--rx-elevated)', border: '1px solid var(--rx-rim)' }}
            >
              <RotateCcw size={14} />
              Reset Demo Data
            </button>
          )}
        </div>
      </section>

      {/* Keyboard shortcuts */}
      <section
        className="rounded-2xl p-5 space-y-3"
        style={{ background: 'var(--rx-card)', border: '1px solid var(--rx-rim-soft)' }}
      >
        <h2 className="font-bold text-base">Keyboard Shortcuts</h2>
        <div className="grid grid-cols-1 sm:grid-cols-2 gap-2">
          {SHORTCUTS.map((s) => (
            <div
              key={s.keys}
              className="flex items-center justify-between px-3 py-2 rounded-xl text-xs"
              style={{ background: 'var(--rx-elevated)' }}
            >
              <span style={{ color: 'var(--rx-muted)' }}>{s.action}</span>
              <kbd className="px-2 py-0.5 rounded font-mono font-semibold" style={{ background: 'var(--rx-card)', border: '1px solid var(--rx-rim)' }}>
                {s.keys}
              </kbd>
            </div>
          ))}
        </div>
      </section>

      <section
        className="rounded-2xl p-5 flex items-center gap-4"
        style={{ background: 'var(--rx-card)', border: '1px solid var(--rx-rim-soft)' }}
      >
        <Logo size={46} withWordmark={false} />
        <div className="text-xs space-y-1" style={{ color: 'var(--rx-muted)' }}>
          <div className="font-bold text-sm" style={{ color: 'var(--rx-text)' }}>
            REVOLVIX Web App
          </div>
          <p>
            Bundled preview tracks + persistent IndexedDB local library with Web Audio DSP. Online
            providers include JioSaavn, YouTube, SoundCloud, Audius, Internet Archive, MusicBrainz metadata, LRCLIB
            lyrics, OpenSubsonic self-hosted servers, Spotify PKCE import, and Supabase cloud sync.
          </p>
        </div>
      </section>
    </div>
  );

  const renderAccount = () => (
    <div key="account" className="rx-view-enter px-4 sm:px-8 py-8 flex flex-col items-center">
      <div className="w-full max-w-md space-y-5">
        <div className="flex items-center gap-3">
          <button
            onClick={() => onNavigate({ kind: 'settings' })}
            className="p-2 rounded-full hover:bg-white/10 cursor-pointer"
            style={{ color: 'var(--rx-text)' }}
            aria-label="Back to settings"
          >
            <ArrowLeft size={19} />
          </button>
          <Logo size={28} withWordmark={false} />
          <h1 className="text-2xl font-extrabold tracking-tight">REVOLVIX account</h1>
        </div>
        <AccountPanel
          config={cloudConfig}
          session={cloudSession}
          devices={cloudDevices}
          remoteDevices={remoteDevices}
          syncBusy={cloudSyncBusy}
          deviceId={deviceId}
          onSaveConfig={onSaveCloudConfig}
          onSessionChange={onCloudSessionChange}
          onSyncNow={onCloudSyncNow}
          onRevokeDevice={onCloudRevokeDevice}
          onRemoteCommand={onCloudRemoteCommand}
        />
      </div>
    </div>
  );

  return (
    <main className="flex-1 h-full overflow-y-auto min-w-0 relative">
      {renderTopBar()}
      {view.kind === 'home' && renderHome()}
      {view.kind === 'search' && renderSearch()}
      {view.kind === 'library' && renderLibrary(view.tab)}
      {view.kind === 'liked' && renderLiked()}
      {view.kind === 'playlist' && renderPlaylist(view.id)}
      {view.kind === 'album' && renderCollection('album', view.name)}
      {view.kind === 'artist' && renderCollection('artist', view.name)}
      {view.kind === 'settings' && renderSettings()}
      {view.kind === 'account' && renderAccount()}
    </main>
  );
}
