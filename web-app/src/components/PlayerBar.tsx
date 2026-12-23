import { useState, useRef, useEffect } from 'react';
import {
  MonitorSpeaker,
  Heart,
  ListMusic,
  Maximize2,
  Mic2,
  Pause,
  Play,
  Radio,
  Repeat,
  Repeat1,
  Shuffle,
  SkipBack,
  SkipForward,
  SlidersHorizontal,
  Volume2,
  VolumeX,
} from 'lucide-react';
import type { RepeatMode, Track } from '../types';
import { formatTime } from '../utils/format';

interface PlayerBarProps {
  currentTrack: Track | null;
  isPlaying: boolean;
  currentTime: number;
  duration: number;
  volume: number;
  isMuted: boolean;
  shuffleActive: boolean;
  repeatMode: RepeatMode;
  playbackRate: number;
  sleepRemainingSec: number | null;
  crossfadeSec: number;
  isLiked: boolean;
  lyricsOpen: boolean;
  onDevices: () => void;
  queueOpen: boolean;
  onPlayPause: () => void;
  onNext: () => void;
  onPrevious: () => void;
  onShuffle: () => void;
  onRepeat: () => void;
  onSeek: (time: number) => void;
  onVolumeChange: (vol: number) => void;
  onToggleMute: () => void;
  onToggleLike: () => void;
  onToggleLyrics: () => void;
  onToggleQueue: () => void;
  onStartRadio: () => void;
  onOpenAudioPipeline: () => void;
  onOpenFullscreen: () => void;
  onPlaybackRateChange: (rate: number) => void;
  onSleepTimerChange: (minutes: number | null) => void;
}

export function PlayerBar({
  currentTrack,
  isPlaying,
  currentTime,
  duration,
  volume,
  isMuted,
  shuffleActive,
  repeatMode,
  playbackRate,
  sleepRemainingSec,
  crossfadeSec,
  isLiked,
  lyricsOpen,
  onDevices,
  queueOpen,
  onPlayPause,
  onNext,
  onPrevious,
  onShuffle,
  onRepeat,
  onSeek,
  onVolumeChange,
  onToggleMute,
  onToggleLike,
  onToggleLyrics,
  onToggleQueue,
  onStartRadio,
  onOpenAudioPipeline,
  onOpenFullscreen,
  onPlaybackRateChange,
  onSleepTimerChange,
}: PlayerBarProps) {
  const [controlsOpen, setControlsOpen] = useState(false);
  const controlsRef = useRef<HTMLDivElement>(null);

  useEffect(() => {
    if (!controlsOpen) return;
    const onDown = (e: MouseEvent) => {
      if (controlsRef.current && !controlsRef.current.contains(e.target as Node)) {
        setControlsOpen(false);
      }
    };
    document.addEventListener('mousedown', onDown);
    return () => document.removeEventListener('mousedown', onDown);
  }, [controlsOpen]);

  const effectiveDuration = duration > 0 ? duration : currentTrack?.duration ?? 0;
  const progress =
    effectiveDuration > 0
      ? Math.min(100, Math.max(0, (currentTime / effectiveDuration) * 100))
      : 0;
  const displayVol = isMuted ? 0 : volume;

  return (
    <footer
      className="rx-glass h-[90px] px-3 sm:px-5 flex items-center justify-between gap-2 sm:gap-4 shrink-0 z-30"
      style={{
        borderLeft: 'none',
        borderRight: 'none',
        borderBottom: 'none',
      }}
    >
      {/* Left: Currently Playing */}
      <div className="flex items-center gap-2 sm:gap-3 flex-1 lg:flex-none lg:w-64 xl:w-72 min-w-0">
        {currentTrack ? (
          <>
            <button
              onClick={onOpenFullscreen}
              className="relative w-12 h-12 sm:w-14 sm:h-14 rounded-xl overflow-hidden shrink-0 cursor-pointer group"
              title="Open Now Playing"
              aria-label="Open Now Playing"
            >
              <img
                src={currentTrack.cover}
                alt={currentTrack.title}
                className="w-full h-full object-cover"
              />
              <span className="absolute inset-0 bg-black/40 opacity-0 group-hover:opacity-100 flex items-center justify-center transition-opacity">
                <Maximize2 size={16} className="text-white" />
              </span>
            </button>
            <div className="min-w-0 flex-1">
              <button
                onClick={onOpenFullscreen}
                className="block text-left text-sm font-semibold truncate w-full cursor-pointer hover:underline"
                style={{ color: 'var(--rx-text)' }}
              >
                {currentTrack.title}
              </button>
              <div className="text-xs truncate" style={{ color: 'var(--rx-muted)' }}>
                {currentTrack.artist}
              </div>
            </div>
            <button
              onClick={onToggleLike}
              className="hidden sm:inline-flex p-2 rounded-full hover:bg-white/10 cursor-pointer shrink-0 transition-colors"
              style={{ color: isLiked ? 'var(--rx-accent)' : 'var(--rx-muted)' }}
              title={isLiked ? 'Remove from Liked Songs' : 'Like song'}
              aria-label={isLiked ? 'Remove from Liked Songs' : 'Like song'}
            >
              <Heart size={18} fill={isLiked ? 'currentColor' : 'none'} />
            </button>
          </>
        ) : (
          <div className="text-xs" style={{ color: 'var(--rx-muted)' }}>
            Pick a song to start listening
          </div>
        )}
      </div>

      {/* Center: Transport + Seek */}
      <div className="shrink-0 sm:flex-1 sm:min-w-[220px] max-w-2xl flex flex-col items-center justify-center min-w-0">
        <div className="flex items-center justify-center gap-2 sm:gap-4 mb-1.5">
          <button
            onClick={onShuffle}
            className="hidden sm:inline-flex p-1.5 rounded-full hover:bg-white/10 cursor-pointer transition-colors"
            style={{ color: shuffleActive ? 'var(--rx-accent)' : 'var(--rx-muted)' }}
            title={shuffleActive ? 'Disable shuffle' : 'Enable shuffle'}
            aria-label={shuffleActive ? 'Disable shuffle' : 'Enable shuffle'}
          >
            <Shuffle size={17} />
          </button>
          <button
            onClick={onPrevious}
            disabled={!currentTrack}
            className="p-1.5 rounded-full hover:bg-white/10 cursor-pointer disabled:opacity-40 transition-colors"
            style={{ color: 'var(--rx-text)' }}
            title="Previous track"
            aria-label="Previous track"
          >
            <SkipBack size={19} />
          </button>
          <button
            onClick={onPlayPause}
            disabled={!currentTrack}
            className="w-10 h-10 rounded-full flex items-center justify-center cursor-pointer disabled:opacity-40 hover:scale-105 transition-transform shadow-md"
            style={{
              background: 'var(--rx-accent)',
              color: 'var(--rx-accent-ink)',
            }}
            title={isPlaying ? 'Pause' : 'Play'}
            aria-label={isPlaying ? 'Pause' : 'Play'}
          >
            {isPlaying ? (
              <Pause size={19} fill="currentColor" />
            ) : (
              <Play size={19} fill="currentColor" className="ml-0.5" />
            )}
          </button>
          <button
            onClick={onNext}
            disabled={!currentTrack}
            className="p-1.5 rounded-full hover:bg-white/10 cursor-pointer disabled:opacity-40 transition-colors"
            style={{ color: 'var(--rx-text)' }}
            title="Next track"
            aria-label="Next track"
          >
            <SkipForward size={19} />
          </button>
          <button
            onClick={onRepeat}
            className="hidden sm:inline-flex p-1.5 rounded-full hover:bg-white/10 cursor-pointer transition-colors"
            style={{
              color: repeatMode !== 'off' ? 'var(--rx-accent)' : 'var(--rx-muted)',
            }}
            title={`Repeat: ${repeatMode}`}
            aria-label={`Repeat: ${repeatMode}`}
          >
            {repeatMode === 'one' ? <Repeat1 size={17} /> : <Repeat size={17} />}
          </button>
        </div>

        <div className="hidden sm:flex items-center gap-2.5 w-full">
          <span
            className="text-[11px] tabular-nums w-9 text-right"
            style={{ color: 'var(--rx-muted)' }}
          >
            {formatTime(currentTime)}
          </span>
          <input
            type="range"
            min={0}
            max={Math.max(1, effectiveDuration)}
            step={0.1}
            value={Math.min(currentTime, Math.max(1, effectiveDuration))}
            onChange={(e) => onSeek(Number(e.target.value))}
            disabled={!currentTrack}
            aria-label="Seek position"
            className="rx-slider flex-1"
            style={{
              background: `linear-gradient(to right, var(--rx-accent) 0%, var(--rx-accent) ${progress}%, var(--rx-track-bg) ${progress}%, var(--rx-track-bg) 100%)`,
            }}
          />
          <span
            className="text-[11px] tabular-nums w-9"
            style={{ color: 'var(--rx-muted)' }}
          >
            {formatTime(effectiveDuration)}
          </span>
        </div>
      </div>

      {/* Right: Radio, Lyrics, Queue, Audio controls, Volume, Fullscreen */}
      <div className="flex items-center justify-end gap-1 sm:gap-1.5 xl:w-80 shrink-0">
        <button
          onClick={onStartRadio}
          disabled={!currentTrack}
          className="hidden xl:inline-flex p-2 rounded-lg hover:bg-white/10 cursor-pointer disabled:opacity-40 transition-colors"
          style={{ color: 'var(--rx-muted)' }}
          title="Start Song Radio"
          aria-label="Start Song Radio"
        >
          <Radio size={17} />
        </button>

        <button
          onClick={onToggleLyrics}
          className="hidden md:inline-flex p-2 rounded-lg hover:bg-white/10 cursor-pointer transition-colors"
          style={{ color: lyricsOpen ? 'var(--rx-accent)' : 'var(--rx-muted)' }}
          title="Lyrics"
          aria-label="Lyrics"
        >
          <Mic2 size={17} />
        </button>

        <button onClick={onDevices} title="Connect to a device" aria-label="Connect to a device"
          className="p-2 rounded-lg hover:bg-white/10 cursor-pointer text-[var(--rx-muted)] hover:text-[var(--rx-accent)] transition-colors">
          <MonitorSpeaker size={17} />
        </button>
        <button
          onClick={onToggleQueue}
          className="p-2 rounded-lg hover:bg-white/10 cursor-pointer transition-colors"
          style={{ color: queueOpen ? 'var(--rx-accent)' : 'var(--rx-muted)' }}
          title="Playback queue"
          aria-label="Playback queue"
        >
          <ListMusic size={17} />
        </button>

        <div className="relative hidden md:block" ref={controlsRef}>
          <button
            onClick={() => setControlsOpen((v) => !v)}
            className="p-2 rounded-lg hover:bg-white/10 cursor-pointer transition-colors"
            style={{
              color:
                controlsOpen || playbackRate !== 1 || sleepRemainingSec != null
                  ? 'var(--rx-accent)'
                  : 'var(--rx-muted)',
            }}
            title="Audio controls & sleep timer"
            aria-label="Audio controls"
          >
            <SlidersHorizontal size={16} />
          </button>

          {controlsOpen && (
            <div className="rx-glass absolute bottom-12 right-0 w-64 rounded-2xl p-4 z-50 space-y-4">
              <div>
                <div
                  className="text-xs font-semibold mb-2"
                  style={{ color: 'var(--rx-muted)' }}
                >
                  Playback speed ({playbackRate}×)
                </div>
                <div className="flex flex-wrap gap-1.5">
                  {[0.75, 1, 1.25, 1.5, 2].map((rate) => (
                    <button
                      key={rate}
                      onClick={() => onPlaybackRateChange(rate)}
                      className="px-2.5 py-1 rounded-lg text-xs font-semibold cursor-pointer transition-colors"
                      style={{
                        background:
                          playbackRate === rate
                            ? 'var(--rx-accent)'
                            : 'var(--rx-card)',
                        color:
                          playbackRate === rate
                            ? 'var(--rx-accent-ink)'
                            : 'var(--rx-text)',
                        border: '1px solid var(--rx-rim-soft)',
                      }}
                    >
                      {rate}×
                    </button>
                  ))}
                </div>
              </div>

              <div>
                <div
                  className="text-xs font-semibold mb-2"
                  style={{ color: 'var(--rx-muted)' }}
                >
                  {sleepRemainingSec != null
                    ? `Sleep timer (${Math.ceil(sleepRemainingSec / 60)} min left)`
                    : 'Sleep timer'}
                </div>
                <div className="flex flex-wrap gap-1.5">
                  {[null, 15, 30, 45, 60].map((mins) => (
                    <button
                      key={String(mins)}
                      onClick={() => onSleepTimerChange(mins)}
                      className="px-2.5 py-1 rounded-lg text-xs font-semibold cursor-pointer transition-colors"
                      style={{
                        background:
                          mins === null && sleepRemainingSec == null
                            ? 'var(--rx-accent)'
                            : 'var(--rx-card)',
                        color:
                          mins === null && sleepRemainingSec == null
                            ? 'var(--rx-accent-ink)'
                            : 'var(--rx-text)',
                        border: '1px solid var(--rx-rim-soft)',
                      }}
                    >
                      {mins === null ? 'Off' : `${mins}m`}
                    </button>
                  ))}
                </div>
              </div>

              <button
                onClick={() => {
                  setControlsOpen(false);
                  onOpenAudioPipeline();
                }}
                className="w-full py-2 px-3 rounded-xl text-xs font-bold cursor-pointer flex items-center justify-between"
                style={{
                  background: 'rgba(104, 220, 146, 0.16)',
                  color: 'var(--rx-accent)',
                }}
              >
                <span>Equalizer &amp; Audio Pipeline</span>
                <span>{crossfadeSec > 0 ? `Mix ${crossfadeSec}s` : 'DSP'}</span>
              </button>
            </div>
          )}
        </div>

        <button
          onClick={onToggleMute}
          className="hidden lg:inline-flex p-2 rounded-lg hover:bg-white/10 cursor-pointer transition-colors"
          style={{ color: 'var(--rx-muted)' }}
          title={isMuted ? 'Unmute' : 'Mute'}
          aria-label={isMuted ? 'Unmute' : 'Mute'}
        >
          {isMuted || volume === 0 ? <VolumeX size={17} /> : <Volume2 size={17} />}
        </button>

        <input
          type="range"
          min={0}
          max={100}
          value={displayVol}
          onChange={(e) => onVolumeChange(Number(e.target.value))}
          aria-label="Volume"
          className="rx-slider hidden lg:block w-24"
          style={{
            background: `linear-gradient(to right, var(--rx-accent) 0%, var(--rx-accent) ${displayVol}%, var(--rx-track-bg) ${displayVol}%, var(--rx-track-bg) 100%)`,
          }}
        />

        <button
          onClick={onOpenFullscreen}
          className="hidden sm:inline-flex p-2 rounded-lg hover:bg-white/10 cursor-pointer transition-colors"
          style={{ color: 'var(--rx-muted)' }}
          title="Expand Now Playing"
          aria-label="Expand Now Playing"
        >
          <Maximize2 size={16} />
        </button>
      </div>
    </footer>
  );
}
