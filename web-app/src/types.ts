export type UiTier = 'ultra' | 'balanced' | 'performance';
export type RepeatMode = 'off' | 'all' | 'one';
export type LyricTextSize = 'sm' | 'md' | 'lg' | 'xl';
export type AudioQualityPref = 'lossless' | 'high' | 'saver';

export interface SaavnItem {
  id: string;
  kind: 'playlist' | 'album' | 'song';
  title: string;
  subtitle: string;
  cover: string;
  track?: Track;
}

export type AppView =
  | { kind: 'home' }
  | { kind: 'history'; tab: 'listening' | 'searches' }
  | { kind: 'saavn'; item: SaavnItem }
  | { kind: 'search' }
  | { kind: 'library'; tab?: LibraryTab }
  | { kind: 'liked' }
  | { kind: 'playlist'; id: string }
  | { kind: 'album'; name: string }
  | { kind: 'artist'; name: string }
  | { kind: 'settings' }
  | { kind: 'account' };

export type LibraryTab = 'playlists' | 'songs' | 'albums' | 'artists' | 'recent' | 'server';
export type SearchScope =
  | 'all'
  | 'jiosaavn'
  | 'library'
  | 'playlists'
  | 'audius'
  | 'archive'
  | 'musicbrainz'
  | 'server';

export type TrackSource =
  | 'local'
  | 'online'
  | 'archive'
  | 'musicbrainz'
  | 'server';

export interface Track {
  id: string;
  title: string;
  artist: string;
  album: string;
  genre: string;
  cover: string;
  duration: number; // seconds
  audioUrl: string;
  source: TrackSource;
  formatLabel: string;
  externalUrl?: string;
  metadataOnly?: boolean;
  downloadable?: boolean;
  archiveIdentifier?: string;
  sha256?: string;
  mimeType?: string;
  fileSize?: number;
  importedAt?: number;
}

export interface Listen {
  eventKey?: string;
  trackId: string;
  // Online tracks can be replayed without adding them to the saved library.
  track?: Track;
  playedAt: number;
}

export interface Playlist {
  id: string;
  name: string;
  description: string;
  cover?: string;
  trackIds: string[];
  createdAt: number;
  curated?: boolean;
  source?: 'local' | 'spotify' | 'server';
}

export interface LyricLine {
  time: number; // seconds
  text: string;
}

export interface SavedLyrics {
  plain: string;
  synced?: LyricLine[];
  source: string;
}

export interface ToastMessage {
  id: number;
  text: string;
}

export type EqPresetId = 'flat' | 'bass' | 'vocal' | 'electronic' | 'warm' | 'acoustic';

export interface AudioPipelineSettings {
  eqEnabled: boolean;
  eqPreset: EqPresetId;
  bands: [number, number, number, number, number]; // dB -12..+12 for 60, 230, 910, 3600, 14000 Hz
  bassBoost: number; // 0..10 dB
  spatialAudio: boolean;
  dynamics: boolean;
  skipSilence: boolean;
  crossfadeSec: number; // 0..8
  songRadioAutoplay: boolean;
  audioQuality: AudioQualityPref;
}

export interface PlaybackCheckpoint {
  trackId: string;
  title: string;
  artist: string;
  positionSec: number;
  durationSec: number;
  updatedAt: number;
  sha256?: string;
}

export interface OpenSubsonicConfig {
  origin: string;
  username: string;
  secret: string;
  useApiKey: boolean;
}

export interface CloudConfig {
  origin: string;
  publishableKey: string;
}

export interface CloudSession {
  accessToken: string;
  refreshToken: string;
  expiresAt: number; // epoch ms
  userId: string;
  email: string;
  displayName?: string;
  avatarUrl?: string;
}

export interface CloudDevice {
  id: string;
  label: string;
  platform: 'android' | 'windows' | 'web';
  revokedAt: string | null;
}

export interface RemotePlaybackDevice {
  id: string;
  label: string;
  platform: string;
  instance: string;
  title: string;
  artist: string;
  playing: boolean;
  next: boolean;
  pending?: boolean;
}
