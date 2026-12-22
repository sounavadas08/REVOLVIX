import { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import type {
  AppView,
  AudioPipelineSettings,
  CloudConfig,
  CloudDevice,
  CloudSession,
  OpenSubsonicConfig,
  PlaybackCheckpoint,
  Playlist,
  RemotePlaybackDevice,
  RepeatMode,
  SavedLyrics,
  SearchScope,
  ToastMessage,
  Track,
  UiTier,
} from './types';
import { BUILTIN_PLAYLISTS, BUILTIN_TRACKS } from './data/catalog';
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
  resolveInternetArchiveStream,
  searchAudiusTracks,
  searchItunesPreviews,
} from './utils/online';
import {
  fetchOpenSubsonicPlaylists,
  testOpenSubsonic,
} from './utils/opensubsonic';
import {
  cloudApplyFavorite,
  cloudApplyResume,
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

const DEFAULT_COVER_POOL = [
  '/media/coastline-echo.jpg',
  '/media/north-relay.jpg',
  '/media/june-avenue.jpg',
  '/media/mira-vale.jpg',
];

function isLocalDspEligible(track: Track | null): boolean {
  return Boolean(track && (track.source === 'builtin' || track.source === 'local'));
}

export function App() {
  // Appearance & UI tiers
  const [theme, setTheme] = useState<'dark' | 'light'>(() => loadJson<'dark' | 'light'>('theme', 'dark'));
  const [uiTier, setUiTier] = useState<UiTier>(() => loadJson<UiTier>('uiTier', 'ultra'));
  const [reduceMotion, setReduceMotion] = useState<boolean>(() => loadJson<boolean>('reduceMotion', false));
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
  const [savedOnlineTracks, setSavedOnlineTracks] = useState<Track[]>(() => loadJson<Track[]>('onlineTracks', []));
  const [serverTracks, setServerTracks] = useState<Track[]>([]);
  const [serverPlaylists, setServerPlaylists] = useState<Playlist[]>([]);
  const [durationOverrides, setDurationOverrides] = useState<Record<string, number>>({});
  const [playlists, setPlaylists] = useState<Playlist[]>(() => loadJson<Playlist[]>('playlists', BUILTIN_PLAYLISTS));
  const [likedIdsList, setLikedIdsList] = useState<string[]>(() => loadJson<string[]>('likedIds', ['rx-01', 'rx-04']));
  const [recentIds, setRecentIds] = useState<string[]>(() => loadJson<string[]>('recentIds', ['rx-01', 'rx-02']));
  const [checkpoints, setCheckpoints] = useState<Record<string, PlaybackCheckpoint>>(() =>
    loadJson<Record<string, PlaybackCheckpoint>>('checkpoints', {})
  );
  const [searchHistory, setSearchHistory] = useState<string[]>(() => loadJson<string[]>('searchHistory', []));
  const [lyricsById, setLyricsById] = useState<Record<string, SavedLyrics>>(() =>
    loadJson<Record<string, SavedLyrics>>('lyricsById', {})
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
  const [cloudDevices, setCloudDevices] = useState<CloudDevice[]>([]);
  const [remoteDevices, setRemoteDevices] = useState<RemotePlaybackDevice[]>([]);
  const [cloudSyncBusy, setCloudSyncBusy] = useState(false);
  const [syncCursor, setSyncCursor] = useState<number>(() => loadJson<number>('syncCursor', 0));
  const deviceId = useMemo(() => getOrCreateDeviceId(), []);
  const [spotifyToken, setSpotifyToken] = useState<string | null>(() => getSavedSpotifyToken());

  // Search state
  const [searchQuery, setSearchQuery] = useState('');
  const [searchScope, setSearchScope] = useState<SearchScope>('all');
  const [backupQuery, setBackupQuery] = useState('');

  // Playback state
  const [queue, setQueue] = useState<Track[]>(() => BUILTIN_TRACKS);
  const [queueIndex, setQueueIndex] = useState(0);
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
  const pendingAutoplayRef = useRef(false);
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
    for (const t of [...localTracks, ...BUILTIN_TRACKS, ...serverTracks, ...savedOnlineTracks]) {
      const override = durationOverrides[t.id];
      byId.set(t.id, override && override > 0 ? { ...t, duration: override } : t);
    }
    return Array.from(byId.values());
  }, [localTracks, serverTracks, savedOnlineTracks, durationOverrides]);

  const likedIds = useMemo(() => new Set(likedIdsList), [likedIdsList]);
  const currentTrack = queue[queueIndex] ?? null;
  const activeIsLocal = isLocalDspEligible(currentTrack);

  const getActiveAudio = useCallback(
    () => (isLocalDspEligible(currentTrack) ? localAudioRef.current : streamAudioRef.current),
    [currentTrack]
  );

  const findBackup = (query: string) => {
    getActiveAudio()?.pause();
    pendingAutoplayRef.current = false;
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
  useEffect(() => saveJson('pipeline', pipeline), [pipeline]);
  useEffect(() => saveJson('onlineTracks', savedOnlineTracks), [savedOnlineTracks]);
  useEffect(() => saveJson('playlists', playlists), [playlists]);
  useEffect(() => saveJson('likedIds', likedIdsList), [likedIdsList]);
  useEffect(() => saveJson('recentIds', recentIds), [recentIds]);
  useEffect(() => saveJson('checkpoints', checkpoints), [checkpoints]);
  useEffect(() => saveJson('searchHistory', searchHistory), [searchHistory]);
  useEffect(() => saveJson('lyricsById', lyricsById), [lyricsById]);
  useEffect(() => saveJson('serverConfig', serverConfig), [serverConfig]);
  useEffect(() => saveJson('cloudConfig', cloudConfig), [cloudConfig]);
  useEffect(() => saveJson('cloudSession', cloudSession), [cloudSession]);
  useEffect(() => saveJson('syncCursor', syncCursor), [syncCursor]);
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
      setLocalTracks(loaded.map((l) => l.track));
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
      prev.some((t) => t.id === track.id) ? prev : [track, ...prev].slice(0, 120)
    );
  }, []);

  const pushRecent = useCallback((trackId: string) => {
    setRecentIds((prev) => [trackId, ...prev.filter((id) => id !== trackId)].slice(0, 40));
  }, []);

  const saveCheckpoint = useCallback((track: Track, pos: number, dur: number) => {
    if (!Number.isFinite(pos) || pos < 3) return;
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
  }, []);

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

    if (activeSrcRef.current !== currentTrack.audioUrl) {
      activeSrcRef.current = currentTrack.audioUrl;
      publishInstanceRef.current = crypto.randomUUID();
      crossfadeTriggeredForRef.current = null;
      if (!currentTrack.audioUrl) return;
      active.src = currentTrack.audioUrl;
      active.load();
      setCurrentTime(pendingSeekRef.current ?? 0);
      setLiveDuration(currentTrack.duration);
    }

    const vol = isMuted ? 0 : Math.min(1, Math.max(0, volume / 100));
    active.volume = vol;
    active.muted = isMuted;
    active.playbackRate = playbackRate;

    if (pendingSeekRef.current != null) {
      const target = pendingSeekRef.current;
      pendingSeekRef.current = null;
      try {
        active.currentTime = target;
      } catch {
        active.addEventListener(
          'loadedmetadata',
          () => {
            active.currentTime = target;
          },
          { once: true }
        );
      }
    }

    if (pendingAutoplayRef.current || isPlaying) {
      pendingAutoplayRef.current = false;
      if (useLocal) audioEngineRef.current.resume();
      active
        .play()
        .then(() => {
          setIsPlaying(true);
          pushRecent(currentTrack.id);
        })
        .catch(() => setIsPlaying(false));
    }
  }, [currentTrack?.id, currentTrack?.audioUrl]);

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

  // Skip Silence watcher (DSP analyser, local/builtin tracks only)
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

  const handlePlayList = useCallback(
    async (list: Track[], startIndex: number, startAtSec?: number) => {
      const playable = list.filter((t) => !t.metadataOnly);
      if (playable.length === 0) return;
      const safeIndex = Math.max(0, Math.min(playable.length - 1, startIndex));
      const resolved = await resolveTrackIfNeeded(playable[safeIndex]);
      if (!resolved) return;

      const updated = [...playable];
      updated[safeIndex] = resolved;
      cacheOnlineTrack(resolved);
      pendingSeekRef.current = startAtSec ?? null;
      pendingAutoplayRef.current = true;
      setQueue(updated);
      setQueueIndex(safeIndex);
      setIsPlaying(true);
      pushRecent(resolved.id);

      const audio = isLocalDspEligible(resolved) ? localAudioRef.current : streamAudioRef.current;
      if (activeSrcRef.current === resolved.audioUrl && audio) {
        pendingAutoplayRef.current = false;
        if (audio.error) audio.load();
        audio.currentTime = startAtSec ?? 0;
        if (isLocalDspEligible(resolved)) audioEngineRef.current.resume();
        audio.play().catch(() => setIsPlaying(false));
      }
    },
    [cacheOnlineTrack, pushRecent, resolveTrackIfNeeded]
  );

  // Song Radio generator
  const generateSongRadio = useCallback(
    async (seed: Track, playImmediately: boolean) => {
      if (radioLoadingRef.current) return false;
      radioLoadingRef.current = true;
      if (playImmediately) toast(`Building Song Radio from “${seed.title}”…`);
      try {
        const excluded = new Set(queue.map((t) => t.id));
        excluded.add(seed.id);
        let candidates: Track[] = [];

        if (seed.id.startsWith('audius:')) {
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

        if (candidates.length < 4) {
          const remote = await searchAudiusTracks(
            seed.genre && seed.genre !== 'Local' ? seed.genre : seed.artist,
            10
          );
          candidates = [...candidates, ...remote];
        }

        const unique = candidates.filter((t) => !excluded.has(t.id) && !t.metadataOnly).slice(0, 10);
        if (unique.length === 0) {
          if (playImmediately) toast('No related tracks found for Song Radio.');
          return false;
        }
        unique.forEach(cacheOnlineTrack);
        if (playImmediately) {
          await handlePlayList([seed, ...unique], 0);
          toast(`Song Radio started · ${unique.length} up next`);
        } else {
          setQueue((prev) => [...prev, ...unique]);
          toast(`Song Radio added ${unique.length} tracks to queue`);
        }
        return true;
      } finally {
        radioLoadingRef.current = false;
      }
    },
    [queue, tracks, cacheOnlineTrack, handlePlayList, toast]
  );

  const handlePlayPlaylist = useCallback(
    (pl: Playlist, shuffle = false) => {
      const byId = new Map(tracks.map((t) => [t.id, t]));
      const items = pl.trackIds.map((id) => byId.get(id)).filter((t): t is Track => Boolean(t));
      if (items.length === 0) {
        toast(`“${pl.name}” has no playable songs yet.`);
        return;
      }
      const nextList = shuffle ? [...items].sort(() => Math.random() - 0.5) : items;
      handlePlayList(nextList, 0);
    },
    [tracks, handlePlayList, toast]
  );

  const handlePlayPause = useCallback(() => {
    const audio = getActiveAudio();
    if (!audio || !currentTrack) return;
    if (audio.error) audio.load();
    if (isPlaying) {
      audio.pause();
      setIsPlaying(false);
      saveCheckpoint(currentTrack, audio.currentTime, audio.duration);
    } else {
      if (isLocalDspEligible(currentTrack)) audioEngineRef.current.resume();
      audio
        .play()
        .then(() => {
          setIsPlaying(true);
          pushRecent(currentTrack.id);
        })
        .catch(() => {
          toast('Unable to play this audio source.');
          setIsPlaying(false);
        });
    }
  }, [currentTrack, getActiveAudio, isPlaying, pushRecent, saveCheckpoint, toast]);

  const handleNext = useCallback(
    async (auto = false) => {
      if (queue.length === 0) return;
      const curAudio = getActiveAudio();
      if (auto && repeatMode === 'one' && curAudio) {
        curAudio.currentTime = 0;
        curAudio.play().catch(() => {});
        return;
      }
      let nextIdx = queueIndex + 1;
      if (shuffleActive && queue.length > 1) {
        do {
          nextIdx = Math.floor(Math.random() * queue.length);
        } while (nextIdx === queueIndex);
      } else if (nextIdx >= queue.length) {
        if (repeatMode === 'all' || !auto) {
          nextIdx = 0;
        } else if (pipeline.songRadioAutoplay && currentTrack) {
          const added = await generateSongRadio(currentTrack, false);
          if (added) {
            pendingAutoplayRef.current = true;
            setQueueIndex(queue.length);
            setIsPlaying(true);
          } else {
            setIsPlaying(false);
          }
          return;
        } else {
          setIsPlaying(false);
          return;
        }
      }
      const nextTrack = await resolveTrackIfNeeded(queue[nextIdx]);
      if (!nextTrack) return;
      cacheOnlineTrack(nextTrack);
      pendingAutoplayRef.current = true;
      setQueue((prev) => prev.map((t, i) => (i === nextIdx ? nextTrack : t)));
      setQueueIndex(nextIdx);
      setIsPlaying(true);
      pushRecent(nextTrack.id);
      const audio = isLocalDspEligible(nextTrack) ? localAudioRef.current : streamAudioRef.current;
      if (activeSrcRef.current === nextTrack.audioUrl && audio) {
        pendingAutoplayRef.current = false;
        audio.currentTime = 0;
        audio.play().catch(() => setIsPlaying(false));
      }
    },
    [
      queue,
      queueIndex,
      repeatMode,
      shuffleActive,
      pipeline.songRadioAutoplay,
      currentTrack,
      getActiveAudio,
      resolveTrackIfNeeded,
      cacheOnlineTrack,
      pushRecent,
      generateSongRadio,
    ]
  );

  const handlePrevious = useCallback(() => {
    if (queue.length === 0) return;
    const audio = getActiveAudio();
    if (audio && audio.currentTime > 3) {
      audio.currentTime = 0;
      setCurrentTime(0);
      return;
    }
    const prevIdx = (queueIndex - 1 + queue.length) % queue.length;
    pendingAutoplayRef.current = true;
    setQueueIndex(prevIdx);
    setIsPlaying(true);
    const prevTrack = queue[prevIdx];
    if (prevTrack) {
      cacheOnlineTrack(prevTrack);
      pushRecent(prevTrack.id);
      if (activeSrcRef.current === prevTrack.audioUrl && audio) {
        pendingAutoplayRef.current = false;
        audio.currentTime = 0;
        audio.play().catch(() => setIsPlaying(false));
      }
    }
  }, [queue, queueIndex, getActiveAudio, cacheOnlineTrack, pushRecent]);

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

  // Supabase cloud sync helpers
  const ensureFreshSession = useCallback(async (): Promise<CloudSession | null> => {
    if (!cloudConfig || !cloudSession) return null;
    if (Date.now() < cloudSession.expiresAt - 60_000) return cloudSession;
    try {
      const refreshed = await cloudRefreshSession(cloudConfig, cloudSession.refreshToken);
      setCloudSession(refreshed);
      return refreshed;
    } catch {
      setCloudSession(null);
      toast('Cloud session expired — sign in again to sync.');
      return null;
    }
  }, [cloudConfig, cloudSession, toast]);

  const runCloudSync = useCallback(async () => {
    if (!cloudConfig || !cloudSession) return;
    setCloudSyncBusy(true);
    try {
      const sess = await ensureFreshSession();
      if (!sess) return;
      await cloudRegisterDevice(cloudConfig, sess.accessToken, deviceId);
      const pulled = await cloudPullChanges(cloudConfig, sess.accessToken, deviceId, syncCursor);
      setSyncCursor(pulled.cursor);

      // Apply pulled favorites matching local SHA-256 hashes
      const shaMap = new Map<string, string>();
      for (const t of tracks) if (t.sha256) shaMap.set(t.sha256, t.id);

      const likeAdds: string[] = [];
      const likeRemoves: string[] = [];
      for (const ch of pulled.changes) {
        if (ch.kind === 'favorite') {
          const id = shaMap.get(ch.entity_key);
          if (!id) continue;
          if (ch.data.liked === true) likeAdds.push(id);
          else likeRemoves.push(id);
        } else if (ch.kind === 'resume') {
          const sha = String(ch.data.track_key ?? '');
          const matchedId = shaMap.get(sha);
          if (matchedId) {
            setCheckpoints((prev) => ({
              ...prev,
              [matchedId]: {
                trackId: matchedId,
                title: String(ch.data.title ?? ''),
                artist: String(ch.data.artist ?? ''),
                positionSec: (Number(ch.data.position_ms) || 0) / 1000,
                durationSec: (Number(ch.data.duration_ms) || 0) / 1000,
                updatedAt: Date.now(),
                sha256: sha,
              },
            }));
          }
        }
      }
      if (likeAdds.length || likeRemoves.length) {
        setLikedIdsList((prev) => {
          const set = new Set(prev);
          for (const id of likeAdds) set.add(id);
          for (const id of likeRemoves) set.delete(id);
          return Array.from(set);
        });
      }

      const [devs, playerResp] = await Promise.all([
        cloudListDevices(cloudConfig, sess.accessToken),
        cloudPlayerAction(cloudConfig, sess.accessToken, deviceId, 'list', {}).catch(() => ({
          devices: [],
        })),
      ]);
      setCloudDevices(devs);
      if (Array.isArray(playerResp.devices)) {
        setRemoteDevices(playerResp.devices.filter((d) => d.id !== deviceId));
      }

      // Push current checkpoint if SHA-256 available
      if (currentTrack?.sha256 && currentTime > 3) {
        await cloudApplyResume(cloudConfig, sess.accessToken, deviceId, {
          trackId: currentTrack.id,
          title: currentTrack.title,
          artist: currentTrack.artist,
          album: currentTrack.album,
          positionSec: currentTime,
          durationSec: liveDuration || currentTrack.duration,
          updatedAt: Date.now(),
          sha256: currentTrack.sha256,
        }).catch(() => {});
      }
      toast('Cloud sync complete.');
    } catch (err) {
      toast(err instanceof Error ? err.message : 'Cloud sync failed.');
    } finally {
      setCloudSyncBusy(false);
    }
  }, [
    cloudConfig,
    cloudSession,
    ensureFreshSession,
    deviceId,
    syncCursor,
    tracks,
    currentTrack,
    currentTime,
    liveDuration,
    toast,
  ]);

  // Publish active playback state & poll remote commands when signed in
  useEffect(() => {
    if (!cloudConfig || !cloudSession || !currentTrack) return;
    const id = window.setInterval(async () => {
      try {
        const sess = await ensureFreshSession();
        if (!sess) return;
        const res = await cloudPlayerAction(cloudConfig, sess.accessToken, deviceId, 'publish', {
          instance: publishInstanceRef.current,
          title: currentTrack.title,
          artist: currentTrack.artist,
          playing: isPlaying,
          next: queueIndex + 1 < queue.length,
        });
        if (res.command === 'play' && !isPlaying) handlePlayPause();
        else if (res.command === 'pause' && isPlaying) handlePlayPause();
        else if (res.command === 'next') handleNext(false);
        else if (res.command === 'previous') handlePrevious();
      } catch {
        // Ignore transient network failures.
      }
    }, 5000);
    return () => window.clearInterval(id);
  }, [
    cloudConfig,
    cloudSession,
    currentTrack,
    isPlaying,
    queueIndex,
    queue.length,
    deviceId,
    ensureFreshSession,
    handlePlayPause,
    handleNext,
    handlePrevious,
  ]);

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
      if (cloudConfig && cloudSession && track.sha256) {
        ensureFreshSession().then((sess) => {
          if (sess) {
            cloudApplyFavorite(
              cloudConfig,
              sess.accessToken,
              deviceId,
              {
                sha256: track.sha256!,
                title: track.title,
                artist: track.artist,
                album: track.album,
                durationSec: track.duration,
              },
              nowLiked
            ).catch(() => {});
          }
        });
      }
    },
    [cacheOnlineTrack, cloudConfig, cloudSession, deviceId, ensureFreshSession, toast]
  );

  const handleAddToQueue = useCallback(
    (track: Track) => {
      if (track.metadataOnly) return;
      cacheOnlineTrack(track);
      setQueue((prev) => [...prev, track]);
      toast(`Added “${track.title}” to queue`);
    },
    [cacheOnlineTrack, toast]
  );

  const handlePlayNext = useCallback(
    (track: Track) => {
      if (track.metadataOnly) return;
      cacheOnlineTrack(track);
      setQueue((prev) => {
        const copy = [...prev];
        copy.splice(queueIndex + 1, 0, track);
        return copy;
      });
      toast(`“${track.title}” will play next`);
    },
    [cacheOnlineTrack, queueIndex, toast]
  );

  const handleSelectQueue = useCallback(
    async (idx: number) => {
      if (idx < 0 || idx >= queue.length) return;
      const t = await resolveTrackIfNeeded(queue[idx]);
      if (!t) return;
      cacheOnlineTrack(t);
      pendingAutoplayRef.current = true;
      setQueue((prev) => prev.map((x, i) => (i === idx ? t : x)));
      setQueueIndex(idx);
      setIsPlaying(true);
      pushRecent(t.id);
    },
    [queue, resolveTrackIfNeeded, cacheOnlineTrack, pushRecent]
  );

  const handleMoveQueue = useCallback(
    (idx: number, delta: -1 | 1) => {
      setQueue((prev) => {
        const target = idx + delta;
        if (target <= queueIndex || idx <= queueIndex || target >= prev.length) return prev;
        const copy = [...prev];
        const [moved] = copy.splice(idx, 1);
        copy.splice(target, 0, moved);
        return copy;
      });
    },
    [queueIndex]
  );

  const handleRemoveQueue = useCallback(
    (idx: number) => {
      setQueue((prev) => (idx <= queueIndex || idx >= prev.length ? prev : prev.filter((_, i) => i !== idx)));
    },
    [queueIndex]
  );

  const handleClearUpcoming = useCallback(() => {
    setQueue((prev) => prev.slice(0, queueIndex + 1));
    toast('Cleared upcoming queue');
  }, [queueIndex, toast]);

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
      setPlaylistDialog(null);
      toast(`Created playlist “${name}”`);
      if (!pendingTrack) navigate({ kind: 'playlist', id });
    },
    [cacheOnlineTrack, navigate, toast]
  );

  const handleRenamePlaylistSubmit = useCallback(
    (id: string, name: string, description: string) => {
      setPlaylists((prev) => prev.map((p) => (p.id === id ? { ...p, name, description } : p)));
      setPlaylistDialog(null);
      toast(`Updated “${name}”`);
    },
    [toast]
  );

  const handleDeletePlaylist = useCallback(
    (id: string) => {
      const found = playlists.find((p) => p.id === id);
      setPlaylists((prev) => prev.filter((p) => p.id !== id));
      if (view.kind === 'playlist' && view.id === id) navigate({ kind: 'library', tab: 'playlists' });
      if (found) toast(`Deleted “${found.name}”`);
    },
    [playlists, view, navigate, toast]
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
          if (p.trackIds.includes(track.id)) {
            return { ...p, trackIds: p.trackIds.filter((id) => id !== track.id) };
          }
          added = true;
          return { ...p, trackIds: [...p.trackIds, track.id] };
        })
      );
      setAddToPlaylistTrack(null);
      if (plName) toast(added ? `Added to “${plName}”` : `Removed from “${plName}”`);
    },
    [cacheOnlineTrack, toast]
  );

  const handleToggleTrackInPlaylist = useCallback(
    (playlistId: string, track: Track) => {
      cacheOnlineTrack(track);
      setPlaylists((prev) =>
        prev.map((p) => {
          if (p.id !== playlistId) return p;
          const exists = p.trackIds.includes(track.id);
          return {
            ...p,
            trackIds: exists ? p.trackIds.filter((id) => id !== track.id) : [...p.trackIds, track.id],
          };
        })
      );
    },
    [cacheOnlineTrack]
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
        return { ...p, trackIds: ids };
      })
    );
  }, []);

  const handleRemovePlaylistTrack = useCallback((playlistId: string, index: number) => {
    setPlaylists((prev) =>
      prev.map((p) => (p.id === playlistId ? { ...p, trackIds: p.trackIds.filter((_, i) => i !== index) } : p))
    );
  }, []);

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
          cover: DEFAULT_COVER_POOL[i % DEFAULT_COVER_POOL.length],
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
            savedOnlineTracks: Track[];
            lyricsById: Record<string, SavedLyrics>;
          }>;
          if (Array.isArray(data.savedOnlineTracks)) setSavedOnlineTracks(data.savedOnlineTracks);
          if (Array.isArray(data.playlists)) setPlaylists(data.playlists);
          if (Array.isArray(data.likedIds)) setLikedIdsList(data.likedIds);
          if (Array.isArray(data.recentIds)) setRecentIds(data.recentIds);
          if (data.lyricsById && typeof data.lyricsById === 'object') setLyricsById(data.lyricsById);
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
    [tracks, navigate, toast]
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
    checkpoints,
    searchHistory,
    savedOnlineTracks,
    lyricsById,
    toast,
  ]);

  const handleResetDemoData = useCallback(() => {
    setPlaylists(BUILTIN_PLAYLISTS);
    setLikedIdsList(['rx-01', 'rx-04']);
    setRecentIds(['rx-01', 'rx-02']);
    setCheckpoints({});
    setSearchHistory([]);
    setSavedOnlineTracks([]);
    setLyricsById({});
    setQueue(BUILTIN_TRACKS);
    setQueueIndex(0);
    setCurrentTime(0);
    setIsPlaying(false);
    localAudioRef.current?.pause();
    streamAudioRef.current?.pause();
    toast('Reset library to default REVOLVIX catalog');
  }, [toast]);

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
    navigator.mediaSession.setActionHandler('play', () => handlePlayPause());
    navigator.mediaSession.setActionHandler('pause', () => handlePlayPause());
    navigator.mediaSession.setActionHandler('previoustrack', () => handlePrevious());
    navigator.mediaSession.setActionHandler('nexttrack', () => handleNext(false));
    navigator.mediaSession.setActionHandler('seekto', (details) => {
      if (details.seekTime != null) handleSeek(details.seekTime);
    });
  }, [currentTrack, handlePlayPause, handlePrevious, handleNext, handleSeek]);

  // Global keyboard shortcuts
  useEffect(() => {
    const onKeyDown = (e: KeyboardEvent) => {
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
  ]
    .filter(Boolean)
    .join(' ');

  return (
    <div className={rootClasses} style={{ background: 'var(--rx-canvas)', color: 'var(--rx-text)' }}>
      {/* Dual audio elements: DSP-connected for local/builtin, direct for external non-CORS streams */}
      <audio
        ref={localAudioRef}
        preload="metadata"
        onTimeUpdate={onAudioTimeUpdate}
        onLoadedMetadata={onAudioLoadedMetadata}
        onEnded={() => handleNext(true)}
        onError={() => {
          setIsPlaying(false);
          if (currentTrack && activeIsLocal) toast(`Could not load “${currentTrack.title}”.`);
        }}
      />
      <audio
        ref={streamAudioRef}
        preload="metadata"
        onTimeUpdate={onAudioTimeUpdate}
        onLoadedMetadata={onAudioLoadedMetadata}
        onEnded={() => handleNext(true)}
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
          pipeline={pipeline}
          serverConfig={serverConfig}
          serverVersion={serverVersion}
          serverPlaylists={serverPlaylists}
          cloudConfig={cloudConfig}
          cloudSession={cloudSession}
          cloudDevices={cloudDevices}
          remoteDevices={remoteDevices}
          cloudSyncBusy={cloudSyncBusy}
          deviceId={deviceId}
          spotifyToken={spotifyToken}
          onOpenMobileMenu={() => setMobileMenuOpen(true)}
          onGoBack={goBack}
          onGoForward={goForward}
          onNavigate={navigate}
          onSearchQueryChange={setSearchQuery}
          onSearchScopeChange={setSearchScope}
          onCommitSearchHistory={(q) =>
            setSearchHistory((prev) => [q, ...prev.filter((x) => x.toLowerCase() !== q.toLowerCase())].slice(0, 12))
          }
          onRemoveSearchHistory={(q) => setSearchHistory((prev) => prev.filter((x) => x !== q))}
          onClearSearchHistory={() => setSearchHistory([])}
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
            setRecentIds([]);
            toast('Cleared listening history');
          }}
          onImportAudio={() => fileInputRef.current?.click()}
          onImportFolder={() => folderInputRef.current?.click()}
          onImportPlaylistFile={() => importPlaylistRef.current?.click()}
          onToggleTheme={() => setTheme((t) => (t === 'dark' ? 'light' : 'dark'))}
          onUiTierChange={setUiTier}
          onToggleReduceMotion={() => setReduceMotion((v) => !v)}
          onOpenAudioPipeline={() => setPipelineModalOpen(true)}
          onExportLibrary={handleExportLibrary}
          onResetDemoData={handleResetDemoData}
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
              setRemoteDevices([]);
            }
            setCloudSession(sess);
          }}
          onCloudSyncNow={runCloudSync}
          onCloudRevokeDevice={async (targetId) => {
            if (!cloudConfig || !cloudSession) return;
            const sess = await ensureFreshSession();
            if (!sess) return;
            await cloudRevokeDevice(cloudConfig, sess.accessToken, deviceId, targetId);
            setCloudDevices(await cloudListDevices(cloudConfig, sess.accessToken));
            toast('Device unlinked.');
          }}
          onCloudRemoteCommand={async (device, command) => {
            if (!cloudConfig || !cloudSession) return;
            const sess = await ensureFreshSession();
            if (!sess) return;
            await cloudPlayerAction(cloudConfig, sess.accessToken, deviceId, 'send', {
              target: device.id,
              instance: device.instance,
              command,
            });
            toast(`Sent ${command} to ${device.label}.`);
          }}
          onSpotifyTokenCleared={() => setSpotifyToken(null)}
          onSpotifyImportPlaylist={handleSpotifyImportPlaylist}
          onStartRadioFromTrack={(track) => generateSongRadio(track, true)}
        />

        {(queueOpen || lyricsOpen) && (
          <div className="fixed inset-y-0 right-0 bottom-[90px] z-40 lg:static lg:h-full">
            {queueOpen ? (
              <QueueDrawer
                queue={queue}
                currentIndex={queueIndex}
                isPlaying={isPlaying}
                songRadioAutoplay={pipeline.songRadioAutoplay}
                onToggleSongRadio={() =>
                  setPipeline((p) => ({ ...p, songRadioAutoplay: !p.songRadioAutoplay }))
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

      <PlayerBar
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
        onShuffle={() => setShuffleActive((s) => !s)}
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

      {fullscreenOpen && currentTrack && (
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
          onShuffle={() => setShuffleActive((s) => !s)}
          onRepeat={() => setRepeatMode((m) => (m === 'off' ? 'all' : m === 'all' ? 'one' : 'off'))}
          onSeek={handleSeek}
          onToggleLike={() => handleToggleLike(currentTrack)}
          onSelectQueue={handleSelectQueue}
          onMoveQueue={handleMoveQueue}
          onRemoveQueue={handleRemoveQueue}
          onClearUpcoming={handleClearUpcoming}
        />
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
