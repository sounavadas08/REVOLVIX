import { DeviceList, playbackAction } from './utils/devices';
import { DeviceDialog } from './components/DeviceDialog';
import { usePanel } from './utils/motion';
import { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import type {
  AppView,
  AudioPipelineSettings,
  CloudConfig,
  CloudDevice,
  CloudSession,
  Listen,
  OpenSubsonicConfig,
  PlaybackCheckpoint,
  Playlist,
  RepeatMode,
  SavedLyrics,
  SearchScope,
  ToastMessage,
  Track,
  UiTier,
} from './types';
import { canPlay, historyLimit, moveUpcoming, prepareQueue, recentTracks, rememberSearch, restoreUpcoming, shuffleUpcoming } from './utils/playback';
import { realEntries, realIds, realPlaylists, realTracks } from './utils/libraryCleanup';
import { parseAudioFilename } from './utils/format';
import { AudioEngine, DEFAULT_PIPELINE } from './utils/audioEngine';
import {
  computeSha256Hex,
  deleteLocalTrackBlob,
  loadAllLocalTracks,
  saveLocalTrackBlob,
  updateLocalTrackMetadata,
} from './utils/localDb';
import {
  fetchAudiusRelated,
  decodeTrack,
  parseLrc,
  searchJioSaavn,
  resolveInternetArchiveStream,
  searchAudiusTracks,
  searchItunesPreviews,
} from './utils/online';
import {
  fetchOpenSubsonicPlaylists,
  testOpenSubsonic,
} from './utils/opensubsonic';
import {
  cloudApply,
  cloudListDevices,
  cloudPlayerAction,
  cloudPullChanges,
  cloudRefreshSession,
  cloudRegisterDevice,
  cloudRevokeDevice,
  cloudSignOut,
  getDefaultCloudConfig,
  getOrCreateDeviceId,
} from './utils/cloudSync';
import { AccountReplica, cloudKey, describe } from './utils/replica';
import {
  completeSpotifyPkceIfPresent,
  fetchSpotifyPlaylistTracks,
  getSavedSpotifyToken,
  type SpotifyPlaylistSummary,
} from './utils/spotifyImport';
import { parseM3uPlaylist } from './utils/playlistIo';
import { scoreFuzzyMatch } from './utils/fuzzy';
import { Sidebar } from './components/Sidebar';
import { MainContent } from './components/MainContent';
import { BackupPlayer } from './components/BackupPlayer';
import { PlayerBar } from './components/PlayerBar';
import {
  AddToPlaylistModal,
  AddTracksModal,
  FullscreenPlayer,
  LyricsPanel,
  PlaylistDialog,
  QueueDrawer,
  ToastStack,
} from './components/Overlays';
import { AudioPipelineModal } from './components/AudioPipelineModal';
import { MetadataEditorModal, TrackOptionsModal } from './components/IntegrationsPanels';

const STORAGE_PREFIX = 'revolvix.web.';

function loadJson<T>(key: string, fallback: T): T {
  try {
    const raw = localStorage.getItem(STORAGE_PREFIX + key);
    if (!raw) return fallback;
    return JSON.parse(raw) as T;
  } catch {
    return fallback;
  }
}

function saveJson(key: string, value: unknown): void {
  try {
    localStorage.setItem(STORAGE_PREFIX + key, JSON.stringify(value));
  } catch {
    // Ignore storage quota or private-mode errors.
  }
}

// Preserve the original unscoped keys for guests and never show another
// profile's recents while an account switch is being rendered.
function useProfileValue<T>(key: string, initial: (key: string) => T) {
  const [state, setState] = useState(() => ({ key, value: initial(key) }));
  if (state.key !== key) setState({ key, value: initial(key) });
  useEffect(() => saveJson(state.key, state.value), [state]);
  const update = useCallback((next: T | ((previous: T) => T)) => {
    setState(prev => prev.key !== key ? prev : {
      key, value: typeof next === 'function' ? (next as (v: T) => T)(prev.value) : next,
    });
  }, [key]);
  return [state.value, update] as const;
}

// Some JioSaavn images are available only as thumbnails. Handle the error
// once for cards, song rows, Now Playing, history and both queue views.
function recoverArtwork(event: React.SyntheticEvent) {
  const img = event.target;
  if (!(img instanceof HTMLImageElement) || !img.src) return;
  const url = new URL(img.src);
  if (!url.hostname.endsWith('.saavncdn.com')) return;
  const small = img.src.replace(/500x500(?=\.jpg(?:$|\?))/i, '150x150');
  img.src = small === img.src ? '/revolvix-planet.png' : small;
}

function isLocalDspEligible(track: Track | null): boolean {
  return track?.source === 'local';
}

export function App() {
  // Appearance & UI tiers
  const [theme, setTheme] = useState<'dark' | 'light'>(() => loadJson<'dark' | 'light'>('theme', 'dark'));
  const [uiTier, setUiTier] = useState<UiTier>(() => loadJson<UiTier>('uiTier', 'ultra'));
  const [reduceMotion, setReduceMotion] = useState<boolean>(() => loadJson<boolean>('reduceMotion', false));
  const [blurLyrics, setBlurLyrics] = useState(() => loadJson('blurLyrics', true));
  const [liveBackground, setLiveBackground] = useState(() => loadJson('liveBackground', true));
  const [pipeline, setPipeline] = useState<AudioPipelineSettings>(() => ({
    ...DEFAULT_PIPELINE,
    ...loadJson<Partial<AudioPipelineSettings>>('pipeline', {}),
  }));

  // Atomic navigation stack
  const [nav, setNav] = useState<{ stack: AppView[]; index: number }>({
    stack: [{ kind: 'home' }],
    index: 0,
  });
  const view = nav.stack[nav.index] ?? { kind: 'home' };

  const navigate = useCallback((next: AppView) => {
    setNav((prev) => {
      const cur = prev.stack[prev.index];
      if (JSON.stringify(cur) === JSON.stringify(next)) return prev;
      const sliced = prev.stack.slice(0, prev.index + 1);
      return { stack: [...sliced, next], index: sliced.length };
    });
  }, []);

  const canGoBack = nav.index > 0;
  const canGoForward = nav.index < nav.stack.length - 1;
  const goBack = useCallback(() => setNav((prev) => ({ ...prev, index: Math.max(0, prev.index - 1) })), []);
  const goForward = useCallback(
    () => setNav((prev) => ({ ...prev, index: Math.min(prev.stack.length - 1, prev.index + 1) })),
    []
  );

  // Library & synced metadata
  const [localTracks, setLocalTracks] = useState<Track[]>([]);
  const [savedOnlineTracks, setSavedOnlineTracks] = useState<Track[]>(() => realTracks(loadJson<Track[]>('onlineTracks', [])));
  const [serverTracks, setServerTracks] = useState<Track[]>([]);
  const [serverPlaylists, setServerPlaylists] = useState<Playlist[]>([]);
  const [durationOverrides, setDurationOverrides] = useState<Record<string, number>>({});
  const [playlists, setPlaylists] = useState<Playlist[]>(() => realPlaylists(loadJson<Playlist[]>('playlists', [])));
  const [likedIdsList, setLikedIdsList] = useState<string[]>(() => realIds(loadJson<string[]>('likedIds', [])));
  const [lyricsById, setLyricsById] = useState<Record<string, SavedLyrics>>(() =>
    realEntries(loadJson<Record<string, SavedLyrics>>('lyricsById', {}))
  );

  // Integrations
  const [serverConfig, setServerConfig] = useState<OpenSubsonicConfig | null>(() =>
    loadJson<OpenSubsonicConfig | null>('serverConfig', null)
  );
  const [serverVersion, setServerVersion] = useState<string | null>(null);
  const [cloudConfig, setCloudConfig] = useState<CloudConfig | null>(
    () => loadJson<CloudConfig | null>('cloudConfig', null) ?? getDefaultCloudConfig()
  );
  const [cloudSession, setCloudSession] = useState<CloudSession | null>(() =>
    loadJson<CloudSession | null>('cloudSession', null)
  );
  const profile = cloudSession ? ':' + cloudSession.userId : '';
  const [listens, setListens] = useProfileValue<Listen[]>('listens' + profile, key =>
    loadJson(key, realIds(loadJson<string[]>('recentIds' + profile, [])).map(trackId => ({ trackId, playedAt: 0 })))
  );
  const recentIds = useMemo(() => recentTracks(listens), [listens]);
  const [checkpoints, setCheckpoints] = useProfileValue<Record<string, PlaybackCheckpoint>>(
    'checkpoints' + profile, key => realEntries(loadJson<Record<string, PlaybackCheckpoint>>(key, {})));
  const [searchHistory, setSearchHistory] = useProfileValue<string[]>('searchHistory' + profile, key => loadJson(key, []));
  const [cloudDevices, setCloudDevices] = useState<CloudDevice[]>([]);
  const [devicesOpen, setDevicesOpen] = useState(false);
  const [, refreshDevices] = useState(0);
  const [cloudSyncBusy, setCloudSyncBusy] = useState(false);
  const [cloudSyncStatus, setCloudSyncStatus] = useState<string>('idle');
  const [cloudPendingCount, setCloudPendingCount] = useState<number>(0);
  const deviceId = useMemo(() => getOrCreateDeviceId(profile), [profile]);
  const replicaRef = useRef<AccountReplica | null>(null);
  const syncInFlightRef = useRef(false);
  const syncTimerRef = useRef<number | null>(null);
  const tracksRef = useRef<Track[]>([]);
  const [spotifyToken, setSpotifyToken] = useState<string | null>(() => getSavedSpotifyToken());

  // Search state
  const [searchQuery, setSearchQuery] = useState('');
  const [searchScope, setSearchScope] = useState<SearchScope>('all');
  const [backupQuery, setBackupQuery] = useState('');

  // Playback state
  const [queue, setQueue] = useState<Track[]>([]);
  const [queueIndex, setQueueIndex] = useState(0);
  const [collectionKey, setCollectionKey] = useState('');
  const [playRevision, setPlayRevision] = useState(0);
  const requestRef = useRef(0);
  // null awaits the first playing event. undefined means this play was
  // removed and must not reappear on a later timeupdate or resume.
  const recordedProfile = useRef<string | null | undefined>(null);
  const originalOrder = useRef<Track[]>([]);
  const [isPlaying, setIsPlaying] = useState(false);
  const [currentTime, setCurrentTime] = useState(0);
  const [liveDuration, setLiveDuration] = useState(0);
  const [volume, setVolume] = useState<number>(() => loadJson<number>('volume', 78));
  const [isMuted, setIsMuted] = useState<boolean>(() => loadJson<boolean>('isMuted', false));
  const [shuffleActive, setShuffleActive] = useState<boolean>(() => loadJson<boolean>('shuffle', false));
  const [repeatMode, setRepeatMode] = useState<RepeatMode>(() => loadJson<RepeatMode>('repeat', 'off'));
  const [playbackRate, setPlaybackRate] = useState<number>(() => loadJson<number>('playbackRate', 1));
  const [sleepDeadline, setSleepDeadline] = useState<number | null>(null);
  const [sleepRemainingSec, setSleepRemainingSec] = useState<number | null>(null);

  // Overlays & modals
  const [mobileMenuOpen, setMobileMenuOpen] = useState(false);
  const [queueOpen, setQueueOpen] = useState(false);
  const [lyricsOpen, setLyricsOpen] = useState(false);
  const [fullscreenOpen, setFullscreenOpen] = useState(false);
  const [pipelineModalOpen, setPipelineModalOpen] = useState(false);
  const [menuTrack, setMenuTrack] = useState<Track | null>(null);
  const [editTrack, setEditTrack] = useState<Track | null>(null);
  const [playlistDialog, setPlaylistDialog] = useState<
    | { mode: 'create'; pendingTrack?: Track }
    | { mode: 'rename'; playlist: Playlist }
    | null
  >(null);
  const [addToPlaylistTrack, setAddToPlaylistTrack] = useState<Track | null>(null);
  const [addTracksPlaylistId, setAddTracksPlaylistId] = useState<string | null>(null);
  const [toasts, setToasts] = useState<ToastMessage[]>([]);

  // Refs for dual audio elements + DSP engine
  const localAudioRef = useRef<HTMLAudioElement>(null);
  const streamAudioRef = useRef<HTMLAudioElement>(null);
  const audioEngineRef = useRef<AudioEngine>(new AudioEngine());
  const fileInputRef = useRef<HTMLInputElement>(null);
  const folderInputRef = useRef<HTMLInputElement>(null);
  const importPlaylistRef = useRef<HTMLInputElement>(null);
  const searchInputRef = useRef<HTMLInputElement>(null);
  const blobUrlsRef = useRef<string[]>([]);
  const toastSeqRef = useRef(1);
  const pendingSeekRef = useRef<number | null>(null);
  const activeSrcRef = useRef<string | null>(null);
  const silentSinceRef = useRef<number | null>(null);
  const crossfadeTriggeredForRef = useRef<string | null>(null);
  const radioLoadingRef = useRef(false);
  const publishInstanceRef = useRef<string>(crypto.randomUUID());

  const toast = useCallback((text: string) => {
    const id = toastSeqRef.current++;
    setToasts((prev) => [...prev.slice(-3), { id, text }]);
    window.setTimeout(() => setToasts((prev) => prev.filter((t) => t.id !== id)), 3200);
  }, []);

  // Merge all known tracks with live duration overrides
  const tracks = useMemo(() => {
    const byId = new Map<string, Track>();
    for (const { track } of listens) {
      if (track && !byId.has(track.id)) byId.set(track.id, track);
    }
    for (const t of [...localTracks, ...serverTracks, ...savedOnlineTracks]) {
      const override = durationOverrides[t.id];
      byId.set(t.id, override && override > 0 ? { ...t, duration: override } : t);
    }
    return Array.from(byId.values());
  }, [localTracks, serverTracks, savedOnlineTracks, durationOverrides, listens]);
  tracksRef.current = tracks;

  const likedIds = useMemo(() => new Set(likedIdsList), [likedIdsList]);
  const currentTrack = queue[queueIndex] ?? null;
  const activeIsLocal = isLocalDspEligible(currentTrack);

  const getActiveAudio = useCallback(
    () => (isLocalDspEligible(currentTrack) ? localAudioRef.current : streamAudioRef.current),
    [currentTrack]
  );

  const findBackup = (query: string) => {
    getActiveAudio()?.pause();
    requestRef.current++;
    setIsPlaying(false);
    setBackupQuery(query);
  };

  const activeAddTracksPlaylist = useMemo(
    () => playlists.find((p) => p.id === addTracksPlaylistId) ?? null,
    [playlists, addTracksPlaylistId]
  );

  // Persist state
  useEffect(() => saveJson('theme', theme), [theme]);
  useEffect(() => saveJson('uiTier', uiTier), [uiTier]);
  useEffect(() => saveJson('reduceMotion', reduceMotion), [reduceMotion]);
  useEffect(() => saveJson('blurLyrics', blurLyrics), [blurLyrics]);
  useEffect(() => saveJson('liveBackground', liveBackground), [liveBackground]);
  useEffect(() => saveJson('pipeline', pipeline), [pipeline]);
  useEffect(() => saveJson('onlineTracks', savedOnlineTracks), [savedOnlineTracks]);
  useEffect(() => saveJson('playlists', playlists), [playlists]);
  useEffect(() => saveJson('likedIds', likedIdsList), [likedIdsList]);
  useEffect(() => saveJson('recentIds' + profile, recentIds), [recentIds, profile]);
  useEffect(() => {
    setSearchQuery('');
    setSearchScope('all');
  }, [profile]);
  useEffect(() => saveJson('lyricsById', lyricsById), [lyricsById]);
  useEffect(() => saveJson('serverConfig', serverConfig), [serverConfig]);
  useEffect(() => saveJson('cloudConfig', cloudConfig), [cloudConfig]);
  useEffect(() => saveJson('cloudSession', cloudSession), [cloudSession]);
  useEffect(() => saveJson('volume', volume), [volume]);
  useEffect(() => saveJson('isMuted', isMuted), [isMuted]);
  useEffect(() => saveJson('shuffle', shuffleActive), [shuffleActive]);
  useEffect(() => saveJson('repeat', repeatMode), [repeatMode]);
  useEffect(() => saveJson('playbackRate', playbackRate), [playbackRate]);

  useEffect(() => {
    document.documentElement.classList.toggle('dark', theme === 'dark');
  }, [theme]);

  // Boot: load IndexedDB local files + complete Spotify PKCE return + reconnect saved OpenSubsonic
  useEffect(() => {
    loadAllLocalTracks().then((loaded) => {
      if (loaded.length === 0) return;
      for (const item of loaded) blobUrlsRef.current.push(item.objectUrl);
      setLocalTracks(realTracks(loaded.map((l) => l.track)));
    });

    completeSpotifyPkceIfPresent()
      .then((tok) => {
        if (tok) {
          setSpotifyToken(tok);
          toast('Spotify connected — open Settings to import playlists.');
          navigate({ kind: 'settings' });
        }
      })
      .catch(() => toast('Spotify sign-in could not complete.'));

    if (serverConfig) {
      testOpenSubsonic(serverConfig)
        .then((ver) => {
          setServerVersion(ver);
          return fetchOpenSubsonicPlaylists(serverConfig);
        })
        .then(({ playlists: pls, tracks: trks }) => {
          setServerPlaylists(pls);
          setServerTracks(trks);
        })
        .catch(() => setServerVersion(null));
    }

    return () => {
      for (const u of blobUrlsRef.current) URL.revokeObjectURL(u);
    };
  }, []);

  // Apply Web Audio DSP pipeline changes dynamically
  useEffect(() => {
    audioEngineRef.current.apply(pipeline);
  }, [pipeline]);

  const cacheOnlineTrack = useCallback((track: Track) => {
    if (track.source !== 'online' && track.source !== 'archive') return;
    setSavedOnlineTracks((prev) =>
      [track, ...prev.filter(t => t.id !== track.id)].slice(0, historyLimit)
    );
  }, []);

  // 'playing' confirms decoding actually started. Pausing, seeking and
  // buffering can fire the event again for the same queue selection.
  const onPlaying = (event: React.SyntheticEvent<HTMLAudioElement>) => {
    if (!currentTrack || event.currentTarget !== getActiveAudio() || event.currentTarget.paused) return;
    setIsPlaying(true);
    if (recordedProfile.current !== null) return;
    recordedProfile.current = profile;
    const entry: Listen = { trackId: currentTrack.id, playedAt: Date.now() };
    if (currentTrack.source === 'online' || currentTrack.source === 'archive') entry.track = currentTrack;
    replicaRef.current?.listen(currentTrack, entry);
    setListens(prev => [entry, ...prev].slice(0, historyLimit));
  };

  const saveCheckpoint = useCallback((track: Track, pos: number, dur: number) => {
    if (recordedProfile.current !== profile || !Number.isFinite(pos) || pos < 3) return;
    replicaRef.current?.resume(track, pos);
    setCheckpoints((prev) => ({
      ...prev,
      [track.id]: {
        trackId: track.id,
        title: track.title,
        artist: track.artist,
        positionSec: pos,
        durationSec: dur || track.duration,
        updatedAt: Date.now(),
        sha256: track.sha256,
      },
    }));
  }, [profile, setCheckpoints]);

  // Ensure both audio elements stay mutually exclusive & synced
  useEffect(() => {
    const localEl = localAudioRef.current;
    const streamEl = streamAudioRef.current;
    if (!localEl || !streamEl || !currentTrack) return;

    const useLocal = isLocalDspEligible(currentTrack);
    const active = useLocal ? localEl : streamEl;
    const inactive = useLocal ? streamEl : localEl;
    inactive.pause();

    if (useLocal) {
      audioEngineRef.current.attach(localEl);
      audioEngineRef.current.apply(pipeline);
    }

    // A queue replacement can select the same URL again. Reset the clock
    // even then, but reuse the existing media buffer when possible.
    const src = currentTrack.audioUrl;
    const target = pendingSeekRef.current ?? 0;
    pendingSeekRef.current = null;
    recordedProfile.current = null;
    publishInstanceRef.current = crypto.randomUUID();
    crossfadeTriggeredForRef.current = null;
    silentSinceRef.current = null;
    if (activeSrcRef.current !== src || active.error || !active.getAttribute('src')) {
      activeSrcRef.current = src;
      active.src = src;
      active.load();
    } else {
      active.pause();
    }
    setCurrentTime(target);
    setLiveDuration(currentTrack.duration);
    active.volume = isMuted ? 0 : Math.min(1, Math.max(0, volume / 100));
    active.muted = isMuted;
    active.playbackRate = playbackRate;
    const seek = () => { active.currentTime = target; };
    if (active.readyState > 0) seek();
    else if (target > 0) active.addEventListener('loadedmetadata', seek, { once: true });
    if (useLocal) audioEngineRef.current.resume();
    let stale = false;
    active.play().catch(error => {
      if (!stale && error.name !== 'AbortError') {
        setIsPlaying(false);
        if (error.name === 'NotAllowedError') toast('Press Play to start listening.');
      }
    });
    return () => {
      stale = true;
      active.removeEventListener('loadedmetadata', seek);
    };
  }, [playRevision]);

  // Keep volume / mute / speed synced on both elements
  useEffect(() => {
    const v = isMuted ? 0 : Math.min(1, Math.max(0, volume / 100));
    for (const el of [localAudioRef.current, streamAudioRef.current]) {
      if (!el) continue;
      el.volume = v;
      el.muted = isMuted;
    }
  }, [volume, isMuted]);

  useEffect(() => {
    for (const el of [localAudioRef.current, streamAudioRef.current]) {
      if (el) el.playbackRate = playbackRate;
    }
  }, [playbackRate]);

  // Skip Silence watcher (DSP analyser, local tracks only)
  useEffect(() => {
    if (!isPlaying || !pipeline.skipSilence || !activeIsLocal) {
      silentSinceRef.current = null;
      return;
    }
    const id = window.setInterval(() => {
      const audio = localAudioRef.current;
      if (!audio || audio.paused || !Number.isFinite(audio.duration)) return;
      const rms = audioEngineRef.current.getRmsLevel();
      if (rms < 0.012 && audio.currentTime > 1 && audio.currentTime < audio.duration - 2) {
        if (silentSinceRef.current == null) silentSinceRef.current = Date.now();
        else if (Date.now() - silentSinceRef.current > 1200) {
          audio.currentTime = Math.min(audio.duration - 0.5, audio.currentTime + 1.0);
          silentSinceRef.current = Date.now();
        }
      } else {
        silentSinceRef.current = null;
      }
    }, 200);
    return () => window.clearInterval(id);
  }, [isPlaying, pipeline.skipSilence, activeIsLocal]);

  // Sleep timer
  useEffect(() => {
    if (sleepDeadline == null) {
      setSleepRemainingSec(null);
      return;
    }
    const tick = () => {
      const rem = Math.max(0, Math.round((sleepDeadline - Date.now()) / 1000));
      setSleepRemainingSec(rem);
      if (rem <= 0) {
        requestRef.current++;
        setSleepDeadline(null);
        setSleepRemainingSec(null);
        localAudioRef.current?.pause();
        streamAudioRef.current?.pause();
        setIsPlaying(false);
        toast('Sleep timer ended — playback paused.');
      }
    };
    tick();
    const id = window.setInterval(tick, 1000);
    return () => window.clearInterval(id);
  }, [sleepDeadline, toast]);

  // Resolve Internet Archive item stream URL if needed before playing
  const resolveTrackIfNeeded = useCallback(
    async (track: Track): Promise<Track | null> => {
      if (track.metadataOnly) {
        toast(`“${track.title}” is metadata only. Searching playable streams…`);
        setSearchQuery(`${track.title} ${track.artist}`);
        setSearchScope('all');
        navigate({ kind: 'search' });
        return null;
      }
      if (track.source === 'archive' && track.archiveIdentifier && !track.audioUrl) {
        toast(`Resolving best stream for “${track.title}”…`);
        const resolved = await resolveInternetArchiveStream(track.archiveIdentifier);
        if (!resolved) {
          toast('No playable audio stream found on Internet Archive.');
          return null;
        }
        return {
          ...track,
          audioUrl: resolved.audioUrl,
          formatLabel: resolved.formatLabel,
          duration: resolved.duration || track.duration,
        };
      }
      return track;
    },
    [navigate, toast]
  );

  const startSelection = useCallback(async (
    list: Track[], index: number, startAtSec = 0, origin = '', replace = false,
  ) => {
    const request = ++requestRef.current;
    const selected = list[index];
    if (!selected) return;
    const resolved = await resolveTrackIfNeeded(selected).catch(() => null);
    if (request !== requestRef.current) return;
    if (!resolved?.audioUrl) {
      if (!selected.metadataOnly) toast('This track is unavailable. Choose another song.');
      return;
    }
    const updated = list.slice();
    updated[index] = resolved;
    if (replace) {
      originalOrder.current = updated;
      if (origin) setShuffleActive(false);
    }
    pendingSeekRef.current = startAtSec;
    setBackupQuery('');
    setCollectionKey(origin);
    setQueue(replace && !origin && shuffleActive ? shuffleUpcoming(updated, index) : updated);
    setQueueIndex(index);
    setIsPlaying(true);
    setPlayRevision(n => n + 1);
  }, [resolveTrackIfNeeded, shuffleActive, toast]);

  const handlePlayList = useCallback(
    (list: Track[], startIndex: number, startAtSec = 0, origin = '') => {
      if (list[startIndex]?.metadataOnly) {
        return startSelection(list, startIndex);
      }
      const prepared = prepareQueue(list, startIndex);
      if (!prepared) {
        toast('No playable song at this position.');
        return;
      }
      return startSelection(prepared.tracks, prepared.index, startAtSec, origin, true);
    }, [startSelection, toast]
  );

  const handleSelectQueue = useCallback((index: number) =>
    startSelection(queue, index, 0, collectionKey), [startSelection, queue, collectionKey]);

  // Song Radio generator
  const generateSongRadio = useCallback(
    async (seed: Track, playImmediately: boolean) => {
      if (radioLoadingRef.current) return false;
      const request = ++requestRef.current;
      radioLoadingRef.current = true;
      if (playImmediately) toast(`Building Song Radio from “${seed.title}”…`);
      try {
        const excluded = new Set(queue.map((t) => t.id));
        excluded.add(seed.id);
        let candidates: Track[] = [];

        const saavnSeed = seed.id.startsWith('jiosaavn:');
        if (saavnSeed) {
          const id = encodeURIComponent(seed.id.slice('jiosaavn:'.length));
          try {
            const res = await fetch('/api/music/radio/' + id, { signal: AbortSignal.timeout(10000) });
            if (res.ok) candidates = (await res.json() as Track[]).map(decodeTrack);
          } catch { /* Try the artist catalog if radio is unavailable. */ }
          if (!candidates.some(t => !excluded.has(t.id))) {
            candidates = await searchJioSaavn(seed.artist.split(',')[0]).catch(() => []);
          }
        } else if (seed.id.startsWith('audius:')) {
          const audiusId = seed.id.slice('audius:'.length);
          candidates = await fetchAudiusRelated(audiusId, 12);
        }

        if (candidates.length < 4) {
          const genreMatch = tracks.filter(
            (t) =>
              !excluded.has(t.id) &&
              !t.metadataOnly &&
              (t.genre.toLowerCase() === seed.genre.toLowerCase() ||
                t.artist.toLowerCase() === seed.artist.toLowerCase())
          );
          candidates = [...candidates, ...genreMatch.sort(() => Math.random() - 0.5)];
        }

        if (!saavnSeed && candidates.length < 4) {
          const remote = await searchAudiusTracks(
            seed.genre && seed.genre !== 'Local' ? seed.genre : seed.artist,
            10
          );
          candidates = [...candidates, ...remote];
        }

        if (request !== requestRef.current) return false;
        const titles = new Set([seed.title.trim().toLowerCase()]);
        const unique = candidates.filter(t => {
          const title = t.title.trim().toLowerCase();
          if (excluded.has(t.id) || !canPlay(t) || titles.has(title)) return false;
          titles.add(title);
          excluded.add(t.id);
          return true;
        }).slice(0, 10);
        if (unique.length === 0) {
          if (playImmediately) toast('No related tracks found for Song Radio.');
          return false;
        }
        if (playImmediately) {
          await handlePlayList([seed, ...unique], 0);
          toast(`Song Radio started · ${unique.length} up next`);
        } else {
          await startSelection([...queue, ...unique], queue.length);
          toast(`Song Radio added ${unique.length} tracks to queue`);
        }
        return true;
      } catch {
        if (request === requestRef.current) toast('Song Radio is unavailable.');
        return false;
      } finally {
        radioLoadingRef.current = false;
      }
    },
    [queue, tracks, startSelection, handlePlayList, toast]
  );

  const handlePlayPlaylist = useCallback(
    (pl: Playlist, shuffle = false) => {
      const byId = new Map(tracks.map((t) => [t.id, t]));
      const items = pl.trackIds.map((id) => byId.get(id)).filter((t): t is Track => !!t && canPlay(t));
      if (items.length === 0) {
        toast(`“${pl.name}” has no playable songs yet.`);
        return;
      }
      const nextList = shuffle ? shuffleUpcoming(items, -1) : items;
      handlePlayList(nextList, 0, 0, 'local:' + pl.id);
    },
    [tracks, handlePlayList, toast]
  );

  const handlePlayPause = useCallback(() => {
    const audio = getActiveAudio();
    if (!audio || !currentTrack) return;
    const request = ++requestRef.current;
    if (isPlaying) {
      audio.pause();
      setIsPlaying(false);
      saveCheckpoint(currentTrack, audio.currentTime, audio.duration);
      return;
    }
    if (audio.error) audio.load();
    if (audio.ended) {
      recordedProfile.current = null;
      audio.currentTime = 0;
    }
    if (isLocalDspEligible(currentTrack)) audioEngineRef.current.resume();
    setIsPlaying(true);
    audio.play().catch(() => {
      if (request !== requestRef.current) return;
      toast('Unable to play this audio source.');
      setIsPlaying(false);
    });
  }, [currentTrack, getActiveAudio, isPlaying, saveCheckpoint, toast]);

  const handleShuffle = useCallback(() => {
    requestRef.current++;
    if (shuffleActive) {
      setQueue(restoreUpcoming(queue, queueIndex, originalOrder.current));
      originalOrder.current = [];
    } else {
      originalOrder.current = queue;
      setQueue(shuffleUpcoming(queue, queueIndex));
    }
    setShuffleActive(!shuffleActive);
  }, [queue, queueIndex, shuffleActive]);

  const handleNext = useCallback(
    async (auto = false) => {
      if (!currentTrack) return;
      if (auto && repeatMode === 'one') return handleSelectQueue(queueIndex);
      let nextIdx = queueIndex + 1;
      if (nextIdx >= queue.length) {
        if (repeatMode === 'all' || !auto) nextIdx = 0;
        else {
          setIsPlaying(false);
          if (pipeline.songRadioAutoplay) await generateSongRadio(currentTrack, false);
          return;
        }
      }
      return handleSelectQueue(nextIdx);
    },
    [queue.length, queueIndex, repeatMode, pipeline.songRadioAutoplay, currentTrack, generateSongRadio, handleSelectQueue]
  );

  const handlePrevious = useCallback(() => {
    if (!queue.length) return;
    const audio = getActiveAudio();
    if (audio && audio.currentTime > 3) {
      audio.currentTime = 0;
      setCurrentTime(0);
      return;
    }
    return handleSelectQueue((queueIndex - 1 + queue.length) % queue.length);
  }, [queue.length, queueIndex, getActiveAudio, handleSelectQueue]);

  const handleSeek = useCallback(
    (time: number) => {
      const audio = getActiveAudio();
      if (!audio) return;
      const clamped = Math.max(0, time);
      audio.currentTime = clamped;
      setCurrentTime(clamped);
      if (currentTrack) saveCheckpoint(currentTrack, clamped, audio.duration);
    },
    [currentTrack, getActiveAudio, saveCheckpoint]
  );

  // Supabase cloud sync helpers (portable library sync v2 + AccountReplica outbox)
  const refreshInFlight = useRef<{ session: CloudSession; request: Promise<CloudSession> } | null>(null);
  const ensureFreshSession = useCallback(async (): Promise<CloudSession | null> => {
    if (!cloudConfig || !cloudSession) return null;
    if (Date.now() < cloudSession.expiresAt - 60_000) return cloudSession;
    try {
      // Library sync, player publication and discovery can all notice expiry at once.
      if (refreshInFlight.current?.session !== cloudSession) {
        refreshInFlight.current = {
          session: cloudSession,
          request: cloudRefreshSession(cloudConfig, cloudSession.refreshToken),
        };
      }
      const refreshed = await refreshInFlight.current.request;
      setCloudSession(current => current === cloudSession ? refreshed : current);
      return refreshed;
    } catch (error) {
      const msg = error instanceof Error ? error.message : '';
      if (msg.includes('expired')) {
        setCloudSession(current => current === cloudSession ? null : current);
        toast('Cloud session expired — sign in again to sync.');
      } else {
        setCloudSyncStatus('offline');
      }
      return null;
    } finally {
      if (refreshInFlight.current?.session === cloudSession) refreshInFlight.current = null;
    }
  }, [cloudConfig, cloudSession, toast]);

  const applyReplicaProjection = useCallback(
    (replica: AccountReplica) => {
      const proj = replica.project(tracksRef.current);
      if (proj.online.length > 0) {
        setSavedOnlineTracks((prev) => {
          const byId = new Map(prev.map((t) => [t.id, t]));
          for (const t of proj.online) byId.set(t.id, t);
          return Array.from(byId.values()).slice(0, historyLimit);
        });
      }
      if (proj.likes.size > 0) {
        setLikedIdsList((prev) => {
          const next = new Set(prev);
          for (const [id, liked] of proj.likes) {
            if (liked) next.add(id);
            else next.delete(id);
          }
          return Array.from(next);
        });
      }
      if (proj.playlists.size > 0) {
        setPlaylists((prev) => {
          const byId = new Map(prev.map((p) => [p.id, p]));
          for (const [id, pl] of proj.playlists) {
            if (pl === null) byId.delete(id);
            else byId.set(id, pl);
          }
          return Array.from(byId.values());
        });
      }
      if (proj.searches.length > 0 || Array.from(replica.values().keys()).some((k) => k.startsWith('document:search:'))) {
        setSearchHistory(proj.searches);
      }
      if (proj.listens.length > 0 || Array.from(replica.values().keys()).some((k) => k.startsWith('document:listen:'))) {
        setListens(proj.listens);
      }
      if (Object.keys(proj.checkpoints).length > 0) {
        setCheckpoints((prev) => ({ ...prev, ...proj.checkpoints }));
      }
      if (proj.lyrics.size > 0) {
        setLyricsById((prev) => {
          const next = { ...prev };
          for (const [id, raw] of proj.lyrics) {
            const parsed = parseLrc(raw);
            next[id] = {
              plain: raw,
              synced: parsed.length > 0 ? parsed : undefined,
              source: parsed.length > 0 ? 'Synced' : 'Cloud',
            };
          }
          return next;
        });
      }
      const themePref = proj.prefs.get('theme');
      if (themePref === 'dark' || themePref === 'light') setTheme(themePref);
      const motionPref = proj.prefs.get('reduce-motion');
      if (motionPref === 'on' || motionPref === 'off') setReduceMotion(motionPref === 'on');
      const blurPref = proj.prefs.get('blur-lyrics');
      if (blurPref === 'on' || blurPref === 'off') setBlurLyrics(blurPref === 'on');
      const bgPref = proj.prefs.get('live-background');
      if (bgPref === 'on' || bgPref === 'off') setLiveBackground(bgPref === 'on');
      const qualityPref = proj.prefs.get('glass-quality');
      if (qualityPref === 'ultra' || qualityPref === 'balanced' || qualityPref === 'performance') {
        setUiTier(qualityPref);
      }
      const radioPref = proj.prefs.get('song-radio');
      if (radioPref === 'on' || radioPref === 'off') {
        setPipeline((p) => (p.songRadioAutoplay === (radioPref === 'on') ? p : { ...p, songRadioAutoplay: radioPref === 'on' }));
      }
    },
    [setSearchHistory, setListens, setCheckpoints]
  );

  const runCloudSync = useCallback(async (silent = false) => {
    const replica = replicaRef.current;
    if (!cloudConfig || !cloudSession || !replica || syncInFlightRef.current) return;
    syncInFlightRef.current = true;
    setCloudSyncBusy(true);
    setCloudSyncStatus('syncing');
    try {
      const sess = await ensureFreshSession();
      if (!sess) return;
      await cloudRegisterDevice(cloudConfig, sess.accessToken, deviceId);
      const conflict = await replica.sync(
        (cursor) => cloudPullChanges(cloudConfig, sess.accessToken, deviceId, cursor),
        (edit) => cloudApply(cloudConfig, sess.accessToken, deviceId, edit)
      );
      applyReplicaProjection(replica);
      setCloudPendingCount(replica.state.edits.length);

      setCloudDevices(await cloudListDevices(cloudConfig, sess.accessToken));
      setCloudSyncStatus(conflict ? 'conflict' : 'upToDate');
      if (!silent) toast(conflict ? 'Synced (newer server edit kept).' : 'Cloud sync complete.');
    } catch (err) {
      const msg = err instanceof Error ? err.message : '';
      if (msg.includes('revolvix_device_unavailable')) {
        setCloudSyncStatus('revoked');
      } else if (err instanceof TypeError || /network|fetch|timeout|abort/i.test(msg)) {
        setCloudSyncStatus('offline');
      } else {
        setCloudSyncStatus('unavailable');
      }
      if (!silent) toast(msg || 'Cloud sync failed.');
    } finally {
      syncInFlightRef.current = false;
      setCloudSyncBusy(false);
    }
  }, [cloudConfig, cloudSession, ensureFreshSession, deviceId, applyReplicaProjection, toast]);

  // Mount/unmount AccountReplica per signed-in account and schedule background sync
  useEffect(() => {
    if (!cloudConfig || !cloudSession?.userId) {
      replicaRef.current = null;
      setCloudPendingCount(0);
      setCloudSyncStatus('idle');
      return;
    }
    const replica = new AccountReplica('revolvix.web.replica:' + cloudSession.userId);
    replica.wake = () => {
      setCloudPendingCount(replica.state.edits.length);
      if (syncTimerRef.current != null) window.clearTimeout(syncTimerRef.current);
      syncTimerRef.current = window.setTimeout(() => {
        void runCloudSync(true);
      }, 1200);
    };
    replicaRef.current = replica;
    setCloudPendingCount(replica.state.edits.length);
    applyReplicaProjection(replica);
    void runCloudSync(true);

    const onOnline = () => void runCloudSync(true);
    const onVisible = () => {
      if (document.visibilityState === 'visible') void runCloudSync(true);
    };
    window.addEventListener('online', onOnline);
    document.addEventListener('visibilitychange', onVisible);
    return () => {
      window.removeEventListener('online', onOnline);
      document.removeEventListener('visibilitychange', onVisible);
      if (syncTimerRef.current != null) window.clearTimeout(syncTimerRef.current);
    };
  }, [cloudConfig?.origin, cloudSession?.userId]);

  const connected = !!cloudConfig && !!cloudSession && cloudSyncStatus !== 'revoked';
  const devicesVisible = devicesOpen || view.kind === 'account';
  const deviceList = useMemo(() => new DeviceList(deviceId, async (action, data) => {
    const session = await ensureFreshSession();
    if (!session || !cloudConfig) throw new Error('Sign in required');
    return cloudPlayerAction(cloudConfig, session.accessToken, deviceId, action, data);
  }, () => refreshDevices(n => n + 1)), [cloudConfig, deviceId, ensureFreshSession, devicesVisible, connected]);

  useEffect(() => {
    if (!connected || !devicesVisible) return;
    let stopped = false;
    let timer: number;
    async function poll() {
      await deviceList.refresh();
      if (!stopped) timer = window.setTimeout(poll, 3000);
    }
    void poll();
    return () => { stopped = true; window.clearTimeout(timer); };
  }, [connected, devicesVisible, deviceList]);

  // Read the latest transport state without restarting the heartbeat on every audio tick.
  const transport = useRef({ isPlaying, handleNext, handlePrevious, handlePlayPause });
  useEffect(() => {
    transport.current = { isPlaying, handleNext, handlePrevious, handlePlayPause };
  });
  const hasNext = queueIndex + 1 < queue.length;
  useEffect(() => {
    if (!connected || !currentTrack || !cloudConfig) return;
    const config = cloudConfig;
    const { title, artist } = currentTrack;
    const instance = publishInstanceRef.current;
    let stopped = false;
    let timer: number;
    async function publish() {
      let delay = 3000;
      try {
        const session = await ensureFreshSession();
        if (!session || stopped) return;
        const { command } = await cloudPlayerAction(config, session.accessToken, deviceId, 'publish', {
          instance, title, artist, playing: transport.current.isPlaying, next: hasNext,
        });
        if (stopped || instance !== publishInstanceRef.current) return;
        const player = transport.current;
        const action = playbackAction(command, player.isPlaying, hasNext);
        if (action === 'toggle') player.handlePlayPause();
        if (action === 'next') void player.handleNext(false);
        if (action === 'previous') void player.handlePrevious();
        if (command) delay = 350;
      } catch {
        delay = 5000;
      } finally {
        if (!stopped) timer = window.setTimeout(publish, delay);
      }
    }
    timer = window.setTimeout(publish, 100);
    return () => { stopped = true; window.clearTimeout(timer); };
  }, [connected, cloudConfig, currentTrack?.id, playRevision, hasNext, deviceId, ensureFreshSession]);

  const reduced = reduceMotion || uiTier === 'performance';
  const drawer = usePanel(queueOpen ? 'queue' : lyricsOpen ? 'lyrics' : '', reduced, 32, 0);
  const fullscreen = usePanel(fullscreenOpen && currentTrack ? 'player' : '', reduced, 0, 28);

  const handleToggleLike = useCallback(
    (track: Track) => {
      cacheOnlineTrack(track);
      let nowLiked = false;
      setLikedIdsList((prev) => {
        if (prev.includes(track.id)) {
          toast(`Removed “${track.title}” from Liked Songs`);
          return prev.filter((id) => id !== track.id);
        }
        nowLiked = true;
        toast(`Saved “${track.title}” to Liked Songs`);
        return [track.id, ...prev];
      });
      if (replicaRef.current) {
        const d = describe(track);
        if (d) replicaRef.current.put('favorite', { ...d, liked: nowLiked });
      }
    },
    [cacheOnlineTrack, toast]
  );

  const handleQueueAll = useCallback((items: Track[], next = false) => {
    const songs = items.filter(canPlay);
    if (!songs.length) return;
    if (!queue.length) {
      void handlePlayList(songs, 0);
      return;
    }
    requestRef.current++;
    setQueue(prev => {
      const copy = prev.slice();
      copy.splice(next ? queueIndex + 1 : copy.length, 0, ...songs);
      return copy;
    });
    toast(next ? 'Playing next: ' + songs[0].title :
      songs.length === 1 ? 'Added to queue: ' + songs[0].title : 'Added ' + songs.length + ' songs to queue');
  }, [queue.length, queueIndex, handlePlayList, toast]);

  const handleAddToQueue = useCallback((track: Track) => handleQueueAll([track]), [handleQueueAll]);
  const handlePlayNext = useCallback((track: Track) => handleQueueAll([track], true), [handleQueueAll]);

  const handleMoveQueue = useCallback(
    (idx: number, delta: -1 | 1) => {
      requestRef.current++;
      setQueue(prev => moveUpcoming(prev, queueIndex, idx, delta));
    },
    [queueIndex]
  );

  const handleRemoveQueue = useCallback(
    (idx: number) => {
      requestRef.current++;
      setQueue((prev) => (idx <= queueIndex || idx >= prev.length ? prev : prev.filter((_, i) => i !== idx)));
    },
    [queueIndex]
  );

  const handleClearUpcoming = useCallback(() => {
    requestRef.current++;
    setQueue((prev) => prev.slice(0, queueIndex + 1));
    toast('Cleared upcoming queue');
  }, [queueIndex, toast]);

  const pushPlaylistDoc = useCallback((pl: Playlist | null, deletedId?: string) => {
    const replica = replicaRef.current;
    if (!replica) return;
    if (!pl) {
      if (deletedId) replica.doc('playlist:' + deletedId, null);
      return;
    }
    const byId = new Map(tracksRef.current.map((t) => [t.id, t]));
    const descriptors = pl.trackIds
      .map((tid) => byId.get(tid))
      .filter((t): t is Track => Boolean(t))
      .map((t) => describe(t))
      .filter((d): d is NonNullable<ReturnType<typeof describe>> => Boolean(d));
    replica.doc('playlist:' + pl.id, {
      name: pl.name.slice(0, 150) || 'Playlist',
      description: (pl.description || '').slice(0, 2000),
      tracks: descriptors.slice(0, 1000),
    });
  }, []);

  // Playlist CRUD
  const handleCreatePlaylistSubmit = useCallback(
    (name: string, description: string, pendingTrack?: Track) => {
      if (pendingTrack) cacheOnlineTrack(pendingTrack);
      const id = `pl-${Date.now().toString(36)}`;
      const next: Playlist = {
        id,
        name,
        description,
        cover: pendingTrack?.cover,
        trackIds: pendingTrack ? [pendingTrack.id] : [],
        createdAt: Date.now(),
      };
      setPlaylists((prev) => [next, ...prev]);
      pushPlaylistDoc(next);
      setPlaylistDialog(null);
      toast(`Created playlist “${name}”`);
      if (!pendingTrack) navigate({ kind: 'playlist', id });
    },
    [cacheOnlineTrack, navigate, pushPlaylistDoc, toast]
  );

  const handleRenamePlaylistSubmit = useCallback(
    (id: string, name: string, description: string) => {
      setPlaylists((prev) =>
        prev.map((p) => {
          if (p.id !== id) return p;
          const updated = { ...p, name, description };
          pushPlaylistDoc(updated);
          return updated;
        })
      );
      setPlaylistDialog(null);
      toast(`Updated “${name}”`);
    },
    [pushPlaylistDoc, toast]
  );

  const handleDeletePlaylist = useCallback(
    (id: string) => {
      const found = playlists.find((p) => p.id === id);
      setPlaylists((prev) => prev.filter((p) => p.id !== id));
      pushPlaylistDoc(null, id);
      if (view.kind === 'playlist' && view.id === id) navigate({ kind: 'library', tab: 'playlists' });
      if (found) toast(`Deleted “${found.name}”`);
    },
    [playlists, view, navigate, pushPlaylistDoc, toast]
  );

  const handleAddTrackToPlaylist = useCallback(
    (playlistId: string, track: Track) => {
      cacheOnlineTrack(track);
      let added = false;
      let plName = '';
      setPlaylists((prev) =>
        prev.map((p) => {
          if (p.id !== playlistId) return p;
          plName = p.name;
          let updated: Playlist;
          if (p.trackIds.includes(track.id)) {
            updated = { ...p, trackIds: p.trackIds.filter((id) => id !== track.id) };
          } else {
            added = true;
            updated = { ...p, trackIds: [...p.trackIds, track.id] };
          }
          pushPlaylistDoc(updated);
          return updated;
        })
      );
      setAddToPlaylistTrack(null);
      if (plName) toast(added ? `Added to “${plName}”` : `Removed from “${plName}”`);
    },
    [cacheOnlineTrack, pushPlaylistDoc, toast]
  );

  const handleToggleTrackInPlaylist = useCallback(
    (playlistId: string, track: Track) => {
      cacheOnlineTrack(track);
      setPlaylists((prev) =>
        prev.map((p) => {
          if (p.id !== playlistId) return p;
          const exists = p.trackIds.includes(track.id);
          const updated = {
            ...p,
            trackIds: exists ? p.trackIds.filter((id) => id !== track.id) : [...p.trackIds, track.id],
          };
          pushPlaylistDoc(updated);
          return updated;
        })
      );
    },
    [cacheOnlineTrack, pushPlaylistDoc]
  );

  const handleMovePlaylistTrack = useCallback((playlistId: string, index: number, delta: -1 | 1) => {
    setPlaylists((prev) =>
      prev.map((p) => {
        if (p.id !== playlistId) return p;
        const target = index + delta;
        if (target < 0 || target >= p.trackIds.length) return p;
        const ids = [...p.trackIds];
        const [moved] = ids.splice(index, 1);
        ids.splice(target, 0, moved);
        const updated = { ...p, trackIds: ids };
        pushPlaylistDoc(updated);
        return updated;
      })
    );
  }, [pushPlaylistDoc]);

  const handleRemovePlaylistTrack = useCallback((playlistId: string, index: number) => {
    setPlaylists((prev) =>
      prev.map((p) => {
        if (p.id !== playlistId) return p;
        const updated = { ...p, trackIds: p.trackIds.filter((_, i) => i !== index) };
        pushPlaylistDoc(updated);
        return updated;
      })
    );
  }, [pushPlaylistDoc]);

  // Import local files or folders into IndexedDB
  const handleFilesSelected = useCallback(
    async (e: React.ChangeEvent<HTMLInputElement>) => {
      const files = Array.from(e.target.files ?? []).filter(
        (f) => f.type.startsWith('audio/') || /\.(mp3|flac|wav|m4a|ogg|opus|aac|webm)$/i.test(f.name)
      );
      e.target.value = '';
      if (files.length === 0) return;

      toast(`Importing ${files.length} ${files.length === 1 ? 'file' : 'files'} into local vault…`);
      const existingHashes = new Set(localTracks.map((t) => t.sha256).filter(Boolean));
      const imported: Track[] = [];

      for (let i = 0; i < files.length; i++) {
        const file = files[i];
        const sha256 = await computeSha256Hex(file);
        if (sha256 && existingHashes.has(sha256)) continue;
        if (sha256) existingHashes.add(sha256);

        const url = URL.createObjectURL(file);
        blobUrlsRef.current.push(url);
        const { title, artist } = parseAudioFilename(file.name);
        const ext = file.name.split('.').pop()?.toUpperCase() || 'AUDIO';
        const track: Track = {
          id: `local-${Date.now()}-${i}-${Math.random().toString(36).slice(2, 6)}`,
          title,
          artist,
          album: 'Imported',
          genre: 'Local',
          cover: '/revolvix-planet.png',
          duration: 0,
          audioUrl: url,
          source: 'local',
          formatLabel: ext,
          downloadable: true,
          sha256,
          mimeType: file.type,
          fileSize: file.size,
          importedAt: Date.now(),
        };

        await saveLocalTrackBlob(track, file);
        imported.push(track);

        const probe = new Audio();
        probe.preload = 'metadata';
        probe.src = url;
        probe.onloadedmetadata = () => {
          if (Number.isFinite(probe.duration) && probe.duration > 0) {
            setDurationOverrides((prev) => ({ ...prev, [track.id]: probe.duration }));
            updateLocalTrackMetadata(track.id, { duration: probe.duration });
          }
        };
      }

      if (imported.length === 0) {
        toast('All selected files are already in your local library.');
        return;
      }

      setLocalTracks((prev) => [...imported, ...prev]);
      toast(`Saved ${imported.length} ${imported.length === 1 ? 'track' : 'tracks'} to IndexedDB vault`);
      if (imported.length === 1) handlePlayList([...imported, ...tracks], 0);
      else navigate({ kind: 'library', tab: 'songs' });
    },
    [localTracks, handlePlayList, navigate, toast, tracks]
  );

  // Import M3U/M3U8 or JSON backup
  const handlePlaylistFileSelected = useCallback(
    async (e: React.ChangeEvent<HTMLInputElement>) => {
      const file = e.target.files?.[0];
      e.target.value = '';
      if (!file) return;
      const text = await file.text();
      if (file.name.toLowerCase().endsWith('.json')) {
        try {
          const data = JSON.parse(text) as Partial<{
            playlists: Playlist[];
            likedIds: string[];
            recentIds: string[];
            listens: Listen[];
            searchHistory: string[];
            savedOnlineTracks: Track[];
            lyricsById: Record<string, SavedLyrics>;
          }>;
          if (Array.isArray(data.savedOnlineTracks)) setSavedOnlineTracks(realTracks(data.savedOnlineTracks));
          if (Array.isArray(data.playlists)) setPlaylists(realPlaylists(data.playlists));
          if (Array.isArray(data.likedIds)) setLikedIdsList(realIds(data.likedIds));
          if (Array.isArray(data.listens)) {
            setListens(data.listens.filter(entry =>
              typeof entry?.trackId === 'string' && realIds([entry.trackId]).length &&
              Number.isFinite(entry.playedAt) && entry.playedAt >= 0 && entry.playedAt <= 8640000000000000 &&
              (!entry.track || (entry.track.id === entry.trackId && typeof entry.track.audioUrl === 'string' &&
                ['online', 'archive'].includes(entry.track.source)))
            ).slice(0, historyLimit));
          } else if (Array.isArray(data.recentIds)) {
            setListens(realIds(data.recentIds).map(trackId => ({ trackId, playedAt: 0 })));
          }
          if (Array.isArray(data.searchHistory)) {
            setSearchHistory(data.searchHistory.filter(q => typeof q === 'string')
              .reduceRight<string[]>((acc, q) => rememberSearch(acc, q), []));
          }
          if (data.lyricsById && typeof data.lyricsById === 'object') setLyricsById(realEntries(data.lyricsById));
          toast('Imported REVOLVIX JSON backup.');
        } catch {
          toast('Invalid JSON backup file.');
        }
        return;
      }

      // M3U / M3U8 import
      const parsed = parseM3uPlaylist(text);
      if (parsed.entries.length === 0) {
        toast('No tracks found in playlist file.');
        return;
      }
      const matchedIds: string[] = [];
      for (const entry of parsed.entries) {
        const hit = tracks.find(
          (t) => scoreFuzzyMatch(`${entry.title} ${entry.artist}`, t.title, t.artist, t.album) >= 0.72
        );
        if (hit) matchedIds.push(hit.id);
      }
      const id = `pl-m3u-${Date.now().toString(36)}`;
      setPlaylists((prev) => [
        {
          id,
          name: parsed.name,
          description: `Imported from ${file.name} (${matchedIds.length}/${parsed.entries.length} matched)`,
          trackIds: matchedIds,
          createdAt: Date.now(),
        },
        ...prev,
      ]);
      toast(`Imported “${parsed.name}” (${matchedIds.length}/${parsed.entries.length} matched)`);
      navigate({ kind: 'playlist', id });
    },
    [tracks, navigate, toast, setListens, setSearchHistory]
  );

  // Spotify playlist import with auto-matching against Library -> Audius -> iTunes
  const handleSpotifyImportPlaylist = useCallback(
    async (summary: SpotifyPlaylistSummary) => {
      if (!spotifyToken) return;
      toast(`Importing “${summary.name}” from Spotify…`);
      const entries = await fetchSpotifyPlaylistTracks(spotifyToken, summary.id);
      const matchedIds: string[] = [];
      const newOnline: Track[] = [];

      for (const entry of entries.slice(0, 25)) {
        const q = `${entry.title} ${entry.artist}`;
        const localHit = tracks.find(
          (t) => scoreFuzzyMatch(q, t.title, t.artist, t.album) >= 0.78
        );
        if (localHit) {
          matchedIds.push(localHit.id);
          continue;
        }
        const audius = await searchAudiusTracks(q, 2);
        if (audius.length > 0) {
          newOnline.push(audius[0]);
          matchedIds.push(audius[0].id);
          continue;
        }
        const itunes = await searchItunesPreviews(q, 2);
        if (itunes.length > 0) {
          newOnline.push(itunes[0]);
          matchedIds.push(itunes[0].id);
        }
      }

      if (newOnline.length > 0) {
        setSavedOnlineTracks((prev) => {
          const seen = new Set(prev.map((t) => t.id));
          return [...newOnline.filter((t) => !seen.has(t.id)), ...prev].slice(0, 200);
        });
      }

      const id = `pl-sp-${Date.now().toString(36)}`;
      setPlaylists((prev) => [
        {
          id,
          name: summary.name,
          description: `Imported from Spotify (${matchedIds.length}/${entries.length} matched)`,
          cover: summary.cover,
          trackIds: matchedIds,
          createdAt: Date.now(),
          source: 'spotify',
        },
        ...prev,
      ]);
      toast(`Imported “${summary.name}” (${matchedIds.length}/${entries.length} playable matches)`);
      navigate({ kind: 'playlist', id });
    },
    [spotifyToken, tracks, navigate, toast]
  );

  const handleSaveLyrics = useCallback((trackId: string, lyrics: SavedLyrics) => {
    setLyricsById((prev) => ({ ...prev, [trackId]: lyrics }));
    const replica = replicaRef.current;
    if (replica) {
      const trk = tracksRef.current.find((t) => t.id === trackId);
      const key = trk ? cloudKey(trk) : trackId;
      const serialized = lyrics.synced?.length
        ? lyrics.synced
            .map((l) => {
              const m = Math.floor(l.time / 60).toString().padStart(2, '0');
              const s = Math.floor(l.time % 60).toString().padStart(2, '0');
              const cs = Math.floor((l.time % 1) * 100).toString().padStart(2, '0');
              return `[${m}:${s}.${cs}] ${l.text}`;
            })
            .join('\n')
        : lyrics.plain;
      if (/^[a-zA-Z0-9_.:-]+$/.test(key)) {
        replica.doc('lyrics:' + key, serialized.slice(0, 65000));
      }
    }
  }, []);

  const handleExportLibrary = useCallback(() => {
    const payload = {
      app: 'REVOLVIX Web App',
      exportedAt: new Date().toISOString(),
      theme,
      uiTier,
      reduceMotion,
      pipeline,
      playlists,
      likedIds: likedIdsList,
      recentIds,
      listens,
      checkpoints,
      searchHistory,
      savedOnlineTracks,
      lyricsById,
    };
    const blob = new Blob([JSON.stringify(payload, null, 2)], { type: 'application/json' });
    const url = URL.createObjectURL(blob);
    const a = document.createElement('a');
    a.href = url;
    a.download = `revolvix-library-${new Date().toISOString().slice(0, 10)}.json`;
    a.click();
    URL.revokeObjectURL(url);
    toast('Exported library JSON');
  }, [
    theme,
    uiTier,
    reduceMotion,
    pipeline,
    playlists,
    likedIdsList,
    recentIds,
    listens,
    checkpoints,
    searchHistory,
    savedOnlineTracks,
    lyricsById,
    toast,
  ]);

  // Shared audio event handlers (with AutoMix crossfade & checkpoint persistence)
  const onAudioTimeUpdate = (e: React.SyntheticEvent<HTMLAudioElement>) => {
    const el = e.currentTarget;
    if (el !== getActiveAudio()) return;
    setCurrentTime(el.currentTime);
    if (currentTrack && Math.floor(el.currentTime) % 5 === 0 && el.currentTime > 3) {
      saveCheckpoint(currentTrack, el.currentTime, el.duration);
    }
    // AutoMix soft fade-out before track ends
    if (
      pipeline.crossfadeSec > 0 &&
      Number.isFinite(el.duration) &&
      el.duration > pipeline.crossfadeSec + 2 &&
      el.duration - el.currentTime <= pipeline.crossfadeSec &&
      repeatMode !== 'one'
    ) {
      const ratio = Math.max(0, (el.duration - el.currentTime) / pipeline.crossfadeSec);
      el.volume = (isMuted ? 0 : volume / 100) * ratio;
      if (ratio < 0.08 && crossfadeTriggeredForRef.current !== currentTrack?.id) {
        crossfadeTriggeredForRef.current = currentTrack?.id ?? null;
        handleNext(true);
      }
    }
  };

  const onAudioLoadedMetadata = (e: React.SyntheticEvent<HTMLAudioElement>) => {
    const el = e.currentTarget;
    if (el !== getActiveAudio()) return;
    const d = el.duration;
    if (Number.isFinite(d) && d > 0) {
      setLiveDuration(d);
      if (currentTrack) {
        setDurationOverrides((prev) => (prev[currentTrack.id] === d ? prev : { ...prev, [currentTrack.id]: d }));
      }
    }
  };

  // Media Session API
  useEffect(() => {
    if (!('mediaSession' in navigator) || !currentTrack) return;
    navigator.mediaSession.metadata = new MediaMetadata({
      title: currentTrack.title,
      artist: currentTrack.artist,
      album: currentTrack.album,
      artwork: [{ src: currentTrack.cover, sizes: '400x400', type: 'image/jpeg' }],
    });
    navigator.mediaSession.setActionHandler('play', () => { if (!isPlaying) handlePlayPause(); });
    navigator.mediaSession.setActionHandler('pause', () => { if (isPlaying) handlePlayPause(); });
    navigator.mediaSession.setActionHandler('previoustrack', () => handlePrevious());
    navigator.mediaSession.setActionHandler('nexttrack', () => handleNext(false));
    navigator.mediaSession.setActionHandler('seekto', (details) => {
      if (details.seekTime != null) handleSeek(details.seekTime);
    });
  }, [currentTrack, isPlaying, handlePlayPause, handlePrevious, handleNext, handleSeek]);

  // Global keyboard shortcuts
  useEffect(() => {
    const onKeyDown = (e: KeyboardEvent) => {
      if (document.querySelector('dialog[open]')) return;
      const target = e.target as HTMLElement | null;
      const typing =
        target &&
        (target.tagName === 'INPUT' || target.tagName === 'TEXTAREA' || target.isContentEditable);

      if ((e.ctrlKey || e.metaKey) && (e.key.toLowerCase() === 'k' || e.key.toLowerCase() === 'f')) {
        e.preventDefault();
        navigate({ kind: 'search' });
        window.setTimeout(() => searchInputRef.current?.focus(), 40);
        return;
      }
      if (e.key === 'Escape') {
        if (menuTrack) setMenuTrack(null);
        else if (editTrack) setEditTrack(null);
        else if (pipelineModalOpen) setPipelineModalOpen(false);
        else if (playlistDialog) setPlaylistDialog(null);
        else if (addToPlaylistTrack) setAddToPlaylistTrack(null);
        else if (addTracksPlaylistId) setAddTracksPlaylistId(null);
        else if (fullscreenOpen) setFullscreenOpen(false);
        else if (mobileMenuOpen) setMobileMenuOpen(false);
        else if (queueOpen) setQueueOpen(false);
        else if (lyricsOpen) setLyricsOpen(false);
        return;
      }
      if (typing) return;

      if (e.code === 'Space') {
        e.preventDefault();
        handlePlayPause();
      } else if (e.key === 'ArrowRight') {
        e.preventDefault();
        handleSeek(currentTime + 5);
      } else if (e.key === 'ArrowLeft') {
        e.preventDefault();
        handleSeek(currentTime - 5);
      } else if (e.key === 'ArrowUp') {
        e.preventDefault();
        setIsMuted(false);
        setVolume((v) => Math.min(100, v + 5));
      } else if (e.key === 'ArrowDown') {
        e.preventDefault();
        setVolume((v) => Math.max(0, v - 5));
      } else if (e.key.toLowerCase() === 'm') {
        setIsMuted((m) => !m);
      } else if (e.key.toLowerCase() === 'l' && currentTrack) {
        handleToggleLike(currentTrack);
      } else if (e.key.toLowerCase() === 'f' && currentTrack) {
        setFullscreenOpen((v) => !v);
      }
    };
    window.addEventListener('keydown', onKeyDown);
    return () => window.removeEventListener('keydown', onKeyDown);
  }, [
    navigate,
    menuTrack,
    editTrack,
    pipelineModalOpen,
    playlistDialog,
    addToPlaylistTrack,
    addTracksPlaylistId,
    fullscreenOpen,
    mobileMenuOpen,
    queueOpen,
    lyricsOpen,
    handlePlayPause,
    handleSeek,
    currentTime,
    currentTrack,
    handleToggleLike,
  ]);

  const rootClasses = [
    'h-screen w-screen flex flex-col overflow-hidden select-none',
    theme === 'light' ? 'theme-light' : '',
    `tier-${uiTier}`,
    reduceMotion ? 'tier-reduce' : '',
    blurLyrics ? 'rx-blur-lyrics' : '',
    liveBackground ? 'rx-live' : '',
  ]
    .filter(Boolean)
    .join(' ');

  return (
    <div className={rootClasses} onErrorCapture={recoverArtwork} style={{ background: 'var(--rx-canvas)', color: 'var(--rx-text)' }}>
      {/* Dual audio elements: DSP-connected for local, direct for external non-CORS streams */}
      <audio
        ref={localAudioRef}
        preload="metadata"
        onTimeUpdate={onAudioTimeUpdate}
        onLoadedMetadata={onAudioLoadedMetadata}
        onPlaying={onPlaying}
        onEnded={e => { if (e.currentTarget === getActiveAudio() && crossfadeTriggeredForRef.current !== currentTrack?.id) handleNext(true); }}
        onError={e => {
          if (e.currentTarget !== getActiveAudio() || !e.currentTarget.error) return;
          setIsPlaying(false);
          if (currentTrack && activeIsLocal) toast(`Could not load “${currentTrack.title}”.`);
        }}
      />
      <audio
        ref={streamAudioRef}
        preload="metadata"
        onTimeUpdate={onAudioTimeUpdate}
        onLoadedMetadata={onAudioLoadedMetadata}
        onPlaying={onPlaying}
        onEnded={e => { if (e.currentTarget === getActiveAudio() && crossfadeTriggeredForRef.current !== currentTrack?.id) handleNext(true); }}
        onError={event => {
          if (!currentTrack || activeIsLocal || !event.currentTarget.error) return;
          setIsPlaying(false);
          toast(`Stream unavailable for “${currentTrack.title}”.`);
          if (currentTrack.id.startsWith('jiosaavn:')) {
            findBackup(`${currentTrack.title} ${currentTrack.artist}`);
          }
        }}
      />
      {backupQuery && <BackupPlayer query={backupQuery} onClose={() => setBackupQuery('')} />}

      <input ref={fileInputRef} type="file" accept="audio/*" multiple className="hidden" onChange={handleFilesSelected} />
      <input
        ref={folderInputRef}
        type="file"
        multiple
        // @ts-expect-error webkitdirectory is supported in Chromium/Firefox/Safari
        webkitdirectory=""
        className="hidden"
        onChange={handleFilesSelected}
      />
      <input
        ref={importPlaylistRef}
        type="file"
        accept=".m3u,.m3u8,.json"
        className="hidden"
        onChange={handlePlaylistFileSelected}
      />

      <div className="flex-1 flex min-h-0 overflow-hidden relative">
        <Sidebar
          view={view}
          playlists={playlists}
          likedCount={likedIdsList.length}
          mobileOpen={mobileMenuOpen}
          onCloseMobile={() => setMobileMenuOpen(false)}
          onNavigate={navigate}
          onCreatePlaylist={() => setPlaylistDialog({ mode: 'create' })}
          onImportAudio={() => fileInputRef.current?.click()}
        />

        <MainContent
          onFindBackup={findBackup}
          view={view}
          canGoBack={canGoBack}
          canGoForward={canGoForward}
          tracks={tracks}
          playlists={playlists}
          likedIds={likedIds}
          recentIds={recentIds}
          listens={listens}
          onRemoveListen={index => {
            const removed = listens[index];
            const id = removed.trackId;
            replicaRef.current?.forgetListen(removed, tracksRef.current.find((t) => t.id === id));
            const remaining = listens.filter((_, i) => i !== index);
            setListens(remaining);
            if (!remaining.some(entry => entry.trackId === id)) {
              if (currentTrack?.id === id) recordedProfile.current = undefined;
              setCheckpoints(prev => {
                const copy = { ...prev };
                delete copy[id];
                return copy;
              });
            }
          }}
          collectionKey={collectionKey}
          onTogglePlayback={handlePlayPause}
          onQueueAll={handleQueueAll}
          checkpoints={checkpoints}
          searchHistory={searchHistory}
          searchQuery={searchQuery}
          searchScope={searchScope}
          searchInputRef={searchInputRef}
          currentTrackId={currentTrack?.id ?? null}
          isPlaying={isPlaying}
          theme={theme}
          uiTier={uiTier}
          reduceMotion={reduceMotion}
          blurLyrics={blurLyrics}
          liveBackground={liveBackground}
          onToggleBlurLyrics={() => setBlurLyrics(v => {
            replicaRef.current?.doc('pref:blur-lyrics', !v ? 'on' : 'off');
            return !v;
          })}
          onToggleLiveBackground={() => setLiveBackground(v => {
            replicaRef.current?.doc('pref:live-background', !v ? 'on' : 'off');
            return !v;
          })}
          pipeline={pipeline}
          serverConfig={serverConfig}
          serverVersion={serverVersion}
          serverPlaylists={serverPlaylists}
          cloudConfig={cloudConfig}
          cloudSession={cloudSession}
          cloudDevices={cloudDevices}
          remoteDevices={deviceList.devices}
          remoteMessage={deviceList.message}
          cloudSyncBusy={cloudSyncBusy}
          cloudSyncStatus={cloudSyncStatus}
          cloudPendingCount={cloudPendingCount}
          deviceId={deviceId}
          spotifyToken={spotifyToken}
          onOpenMobileMenu={() => setMobileMenuOpen(true)}
          onGoBack={goBack}
          onGoForward={goForward}
          onNavigate={navigate}
          onSearchQueryChange={setSearchQuery}
          onSearchScopeChange={setSearchScope}
          onCommitSearchHistory={(q) => {
            replicaRef.current?.search(q);
            setSearchHistory(prev => rememberSearch(prev, q));
          }}
          onRemoveSearchHistory={(q) => {
            replicaRef.current?.forgetSearch(q);
            setSearchHistory((prev) => prev.filter((x) => x !== q));
          }}
          onClearSearchHistory={() => {
            replicaRef.current?.forgetSearch();
            setSearchHistory([]);
          }}
          onPlayList={handlePlayList}
          onPlayPlaylist={handlePlayPlaylist}
          onToggleLike={handleToggleLike}
          onAddToQueue={handleAddToQueue}
          onOpenAddToPlaylist={(track) => setAddToPlaylistTrack(track)}
          onOpenTrackMenu={(track) => setMenuTrack(track)}
          onCreatePlaylist={() => setPlaylistDialog({ mode: 'create' })}
          onRenamePlaylist={(playlist) => setPlaylistDialog({ mode: 'rename', playlist })}
          onDeletePlaylist={handleDeletePlaylist}
          onOpenAddTracksModal={(playlist) => setAddTracksPlaylistId(playlist.id)}
          onMovePlaylistTrack={handleMovePlaylistTrack}
          onRemovePlaylistTrack={handleRemovePlaylistTrack}
          onClearRecent={() => {
            recordedProfile.current = undefined;
            if (replicaRef.current) {
              for (const entry of listens) {
                replicaRef.current.forgetListen(entry, tracksRef.current.find((t) => t.id === entry.trackId));
              }
            }
            setListens([]);
            setCheckpoints({});
            toast('Cleared listening history');
          }}
          onImportAudio={() => fileInputRef.current?.click()}
          onImportFolder={() => folderInputRef.current?.click()}
          onImportPlaylistFile={() => importPlaylistRef.current?.click()}
          onToggleTheme={() => setTheme((t) => {
            const next = t === 'dark' ? 'light' : 'dark';
            replicaRef.current?.doc('pref:theme', next);
            return next;
          })}
          onUiTierChange={(tier) => {
            replicaRef.current?.doc('pref:glass-quality', tier);
            setUiTier(tier);
          }}
          onToggleReduceMotion={() => setReduceMotion((v) => {
            replicaRef.current?.doc('pref:reduce-motion', !v ? 'on' : 'off');
            return !v;
          })}
          onOpenAudioPipeline={() => setPipelineModalOpen(true)}
          onExportLibrary={handleExportLibrary}
          onServerConnect={async (cfg, version) => {
            setServerConfig(cfg);
            setServerVersion(version);
            const { playlists: pls, tracks: trks } = await fetchOpenSubsonicPlaylists(cfg);
            setServerPlaylists(pls);
            setServerTracks(trks);
            toast(`Connected to OpenSubsonic server (${pls.length} playlists synced).`);
          }}
          onServerSyncPlaylists={async () => {
            if (!serverConfig) return;
            const { playlists: pls, tracks: trks } = await fetchOpenSubsonicPlaylists(serverConfig);
            setServerPlaylists(pls);
            setServerTracks(trks);
          }}
          onServerDisconnect={() => {
            setServerConfig(null);
            setServerVersion(null);
            setServerPlaylists([]);
            setServerTracks([]);
            toast('Disconnected OpenSubsonic server.');
          }}
          onSaveCloudConfig={setCloudConfig}
          onCloudSessionChange={async (sess) => {
            if (!sess && cloudConfig && cloudSession) {
              await cloudSignOut(cloudConfig, cloudSession.accessToken);
              setCloudDevices([]);
              setDevicesOpen(false);
            }
            setCloudSession(sess);
          }}
          onCloudSyncNow={() => runCloudSync(false)}
          onCloudRevokeDevice={async (targetId) => {
            if (!cloudConfig || !cloudSession) return;
            const sess = await ensureFreshSession();
            if (!sess) return;
            await cloudRevokeDevice(cloudConfig, sess.accessToken, deviceId, targetId);
            setCloudDevices(await cloudListDevices(cloudConfig, sess.accessToken));
            toast('Device unlinked.');
          }}
          onCloudRemoteCommand={(device, command) => deviceList.send(device, command)}
          onSpotifyTokenCleared={() => setSpotifyToken(null)}
          onSpotifyImportPlaylist={handleSpotifyImportPlaylist}
          onStartRadioFromTrack={(track) => generateSongRadio(track, true)}
        />

        {drawer.visible && (
          <div ref={drawer.ref} className="fixed top-0 right-0 bottom-[90px] z-40 max-w-full bg-[var(--rx-canvas)] lg:static lg:h-full lg:bg-transparent">
            {drawer.visible === 'queue' ? (
              <QueueDrawer
                queue={queue}
                currentIndex={queueIndex}
                isPlaying={isPlaying}
                songRadioAutoplay={pipeline.songRadioAutoplay}
                onToggleSongRadio={() =>
                  setPipeline((p) => {
                    const next = !p.songRadioAutoplay;
                    replicaRef.current?.doc('pref:song-radio', next ? 'on' : 'off');
                    return { ...p, songRadioAutoplay: next };
                  })
                }
                onStartRadio={() => currentTrack && generateSongRadio(currentTrack, true)}
                onClose={() => setQueueOpen(false)}
                onSelect={handleSelectQueue}
                onMove={handleMoveQueue}
                onRemove={handleRemoveQueue}
                onClearUpcoming={handleClearUpcoming}
              />
            ) : (
              <LyricsPanel
                track={currentTrack}
                currentTime={currentTime}
                savedLyrics={currentTrack ? lyricsById[currentTrack.id] ?? null : null}
                onSaveLyrics={handleSaveLyrics}
                onSeek={handleSeek}
                onClose={() => setLyricsOpen(false)}
              />
            )}
          </div>
        )}
      </div>

      {devicesOpen && <DeviceDialog devices={deviceList.devices} signedIn={connected}
        reduced={reduced} message={deviceList.message} send={(d, cmd) => deviceList.send(d, cmd)}
        close={() => setDevicesOpen(false)}
        account={() => { setDevicesOpen(false); navigate({ kind: 'account' }); }} />}
      <PlayerBar
        onDevices={() => setDevicesOpen(true)}
        currentTrack={currentTrack}
        isPlaying={isPlaying}
        currentTime={currentTime}
        duration={liveDuration}
        volume={volume}
        isMuted={isMuted}
        shuffleActive={shuffleActive}
        repeatMode={repeatMode}
        playbackRate={playbackRate}
        sleepRemainingSec={sleepRemainingSec}
        crossfadeSec={pipeline.crossfadeSec}
        isLiked={currentTrack ? likedIds.has(currentTrack.id) : false}
        lyricsOpen={lyricsOpen}
        queueOpen={queueOpen}
        onPlayPause={handlePlayPause}
        onNext={() => handleNext(false)}
        onPrevious={handlePrevious}
        onShuffle={handleShuffle}
        onRepeat={() => setRepeatMode((m) => (m === 'off' ? 'all' : m === 'all' ? 'one' : 'off'))}
        onSeek={handleSeek}
        onVolumeChange={(v) => {
          setVolume(v);
          if (v > 0 && isMuted) setIsMuted(false);
        }}
        onToggleMute={() => setIsMuted((m) => !m)}
        onToggleLike={() => currentTrack && handleToggleLike(currentTrack)}
        onToggleLyrics={() => {
          setLyricsOpen((v) => !v);
          setQueueOpen(false);
        }}
        onToggleQueue={() => {
          setQueueOpen((v) => !v);
          setLyricsOpen(false);
        }}
        onStartRadio={() => currentTrack && generateSongRadio(currentTrack, true)}
        onOpenAudioPipeline={() => setPipelineModalOpen(true)}
        onOpenFullscreen={() => currentTrack && setFullscreenOpen(true)}
        onPlaybackRateChange={(r) => {
          setPlaybackRate(r);
          toast(`Playback speed ${r}×`);
        }}
        onSleepTimerChange={(mins) => {
          if (mins == null) {
            setSleepDeadline(null);
            toast('Sleep timer off');
          } else {
            setSleepDeadline(Date.now() + mins * 60_000);
            toast(`Sleep timer set for ${mins} min`);
          }
        }}
      />

      {fullscreen.visible && currentTrack && (
        <div ref={fullscreen.ref} className="fixed inset-0 z-[60]">
        <FullscreenPlayer
          track={currentTrack}
          isPlaying={isPlaying}
          currentTime={currentTime}
          duration={liveDuration}
          shuffleActive={shuffleActive}
          repeatMode={repeatMode}
          isLiked={likedIds.has(currentTrack.id)}
          queue={queue}
          currentIndex={queueIndex}
          savedLyrics={lyricsById[currentTrack.id] ?? null}
          onSaveLyrics={handleSaveLyrics}
          onClose={() => setFullscreenOpen(false)}
          onPlayPause={handlePlayPause}
          onNext={() => handleNext(false)}
          onPrevious={handlePrevious}
          onShuffle={handleShuffle}
          onRepeat={() => setRepeatMode((m) => (m === 'off' ? 'all' : m === 'all' ? 'one' : 'off'))}
          onSeek={handleSeek}
          onToggleLike={() => handleToggleLike(currentTrack)}
          onSelectQueue={handleSelectQueue}
          onMoveQueue={handleMoveQueue}
          onRemoveQueue={handleRemoveQueue}
          onClearUpcoming={handleClearUpcoming}
          onAddToPlaylist={() => setAddToPlaylistTrack(currentTrack)}
          onOpenOptions={() => setMenuTrack(currentTrack)}
          onOpenAudioControls={() => setPipelineModalOpen(true)}
        />
        </div>
      )}

      {pipelineModalOpen && (
        <AudioPipelineModal
          settings={pipeline}
          dspActiveForCurrent={activeIsLocal}
          onChange={setPipeline}
          onClose={() => setPipelineModalOpen(false)}
        />
      )}

      {menuTrack && (
        <TrackOptionsModal
          track={menuTrack}
          onClose={() => setMenuTrack(null)}
          onPlayNext={() => handlePlayNext(menuTrack)}
          onAddToQueue={() => handleAddToQueue(menuTrack)}
          onStartRadio={() => generateSongRadio(menuTrack, true)}
          onFindPlayable={() => {
            setSearchQuery(`${menuTrack.title} ${menuTrack.artist}`);
            setSearchScope('all');
            navigate({ kind: 'search' });
          }}
          onGoToAlbum={() => navigate({ kind: 'album', name: menuTrack.album || 'Single' })}
          onGoToArtist={() => navigate({ kind: 'artist', name: menuTrack.artist || 'Unknown Artist' })}
          onAddToPlaylist={() => setAddToPlaylistTrack(menuTrack)}
          onEditMetadata={menuTrack.source === 'local' ? () => setEditTrack(menuTrack) : undefined}
          onDeleteLocal={
            menuTrack.source === 'local'
              ? async () => {
                  await deleteLocalTrackBlob(menuTrack.id);
                  setLocalTracks((prev) => prev.filter((t) => t.id !== menuTrack.id));
                  setLikedIdsList((prev) => prev.filter((id) => id !== menuTrack.id));
                  setPlaylists((prev) =>
                    prev.map((p) => ({ ...p, trackIds: p.trackIds.filter((id) => id !== menuTrack.id) }))
                  );
                  toast(`Removed “${menuTrack.title}” from local vault`);
                }
              : undefined
          }
        />
      )}

      {editTrack && (
        <MetadataEditorModal
          track={editTrack}
          onCancel={() => setEditTrack(null)}
          onSave={async (patch) => {
            await updateLocalTrackMetadata(editTrack.id, patch);
            setLocalTracks((prev) => prev.map((t) => (t.id === editTrack.id ? { ...t, ...patch } : t)));
            setQueue((prev) => prev.map((t) => (t.id === editTrack.id ? { ...t, ...patch } : t)));
            setEditTrack(null);
            toast('Track metadata updated.');
          }}
        />
      )}

      {playlistDialog?.mode === 'create' && (
        <PlaylistDialog
          mode="create"
          onCancel={() => setPlaylistDialog(null)}
          onSubmit={(name, desc) => handleCreatePlaylistSubmit(name, desc, playlistDialog.pendingTrack)}
        />
      )}

      {playlistDialog?.mode === 'rename' && (
        <PlaylistDialog
          mode="rename"
          initialName={playlistDialog.playlist.name}
          initialDescription={playlistDialog.playlist.description}
          onCancel={() => setPlaylistDialog(null)}
          onSubmit={(name, desc) => handleRenamePlaylistSubmit(playlistDialog.playlist.id, name, desc)}
        />
      )}

      {addToPlaylistTrack && (
        <AddToPlaylistModal
          track={addToPlaylistTrack}
          playlists={playlists}
          onClose={() => setAddToPlaylistTrack(null)}
          onAdd={(plId) => handleAddTrackToPlaylist(plId, addToPlaylistTrack)}
          onCreateNew={() => {
            const pending = addToPlaylistTrack;
            setAddToPlaylistTrack(null);
            setPlaylistDialog({ mode: 'create', pendingTrack: pending });
          }}
        />
      )}

      {activeAddTracksPlaylist && (
        <AddTracksModal
          playlist={activeAddTracksPlaylist}
          allTracks={tracks}
          onClose={() => setAddTracksPlaylistId(null)}
          onToggleTrack={(track) => handleToggleTrackInPlaylist(activeAddTracksPlaylist.id, track)}
        />
      )}

      <ToastStack toasts={toasts} />
    </div>
  );
}

export default App;
