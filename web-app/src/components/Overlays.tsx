import { useState, useEffect, useLayoutEffect, useRef } from 'react';
import {
  ArrowDown,
  ArrowUp,
  Download,
  FastForward,
  Heart,
  List,
  ListMusic,
  MessageSquareQuote,
  Mic2,
  MoreVertical,
  Pause,
  Play,
  Plus,
  Radio,
  Repeat,
  Repeat1,
  Rewind,
  Shuffle,
  SlidersHorizontal,
  Trash2,
  Upload,
  X,
} from 'lucide-react';
import type { LyricTextSize, Playlist, RepeatMode, SavedLyrics, ToastMessage, Track } from '../types';
import { formatTime } from '../utils/format';
import { fetchLyrics, parseLrc } from '../utils/online';
import { exportLyricsLrc } from '../utils/playlistIo';
import { Logo } from './Logo';

export function ToastStack({ toasts }: { toasts: ToastMessage[] }) {
  if (toasts.length === 0) return null;
  return (
    <div className="fixed bottom-28 right-5 z-[90] flex flex-col gap-2 pointer-events-none">
      {toasts.map((t) => (
        <div
          key={t.id}
          className="rx-glass px-4 py-2.5 rounded-xl text-sm font-medium max-w-xs"
          style={{ color: 'var(--rx-text)' }}
        >
          {t.text}
        </div>
      ))}
    </div>
  );
}

interface PlaylistDialogProps {
  mode: 'create' | 'rename';
  initialName?: string;
  initialDescription?: string;
  onCancel: () => void;
  onSubmit: (name: string, description: string) => void;
}

export function PlaylistDialog({
  mode,
  initialName = '',
  initialDescription = '',
  onCancel,
  onSubmit,
}: PlaylistDialogProps) {
  const [name, setName] = useState(initialName);
  const [description, setDescription] = useState(initialDescription);

  const handleSubmit = (e: React.FormEvent) => {
    e.preventDefault();
    const trimmed = name.trim();
    if (!trimmed) return;
    onSubmit(trimmed, description.trim());
  };

  return (
    <div className="fixed inset-0 z-[70] flex items-center justify-center p-4 bg-black/65">
      <form
        onSubmit={handleSubmit}
        className="rx-glass w-full max-w-md rounded-2xl p-6 space-y-4"
      >
        <div className="flex items-center justify-between">
          <h3 className="text-lg font-bold">
            {mode === 'create' ? 'Create playlist' : 'Rename playlist'}
          </h3>
          <button
            type="button"
            onClick={onCancel}
            className="p-1.5 rounded-lg hover:bg-white/10 cursor-pointer"
            style={{ color: 'var(--rx-muted)' }}
          >
            <X size={18} />
          </button>
        </div>

        <label className="block space-y-1.5">
          <span className="text-xs font-semibold" style={{ color: 'var(--rx-muted)' }}>
            Name
          </span>
          <input
            autoFocus
            value={name}
            onChange={(e) => setName(e.target.value)}
            placeholder="Late night sessions"
            className="w-full px-3.5 py-2.5 rounded-xl text-sm outline-none"
            style={{
              background: 'var(--rx-card)',
              border: '1px solid var(--rx-rim)',
              color: 'var(--rx-text)',
            }}
          />
        </label>

        <label className="block space-y-1.5">
          <span className="text-xs font-semibold" style={{ color: 'var(--rx-muted)' }}>
            Description (optional)
          </span>
          <input
            value={description}
            onChange={(e) => setDescription(e.target.value)}
            placeholder="What vibe is this playlist for?"
            className="w-full px-3.5 py-2.5 rounded-xl text-sm outline-none"
            style={{
              background: 'var(--rx-card)',
              border: '1px solid var(--rx-rim)',
              color: 'var(--rx-text)',
            }}
          />
        </label>

        <div className="flex justify-end gap-2 pt-2">
          <button
            type="button"
            onClick={onCancel}
            className="px-4 py-2 rounded-xl text-sm font-medium cursor-pointer"
            style={{ color: 'var(--rx-muted)' }}
          >
            Cancel
          </button>
          <button
            type="submit"
            disabled={!name.trim()}
            className="px-5 py-2 rounded-xl text-sm font-bold cursor-pointer disabled:opacity-40"
            style={{
              background: 'var(--rx-accent)',
              color: 'var(--rx-accent-ink)',
            }}
          >
            {mode === 'create' ? 'Create' : 'Save'}
          </button>
        </div>
      </form>
    </div>
  );
}

interface AddToPlaylistModalProps {
  track: Track;
  playlists: Playlist[];
  onClose: () => void;
  onAdd: (playlistId: string) => void;
  onCreateNew: () => void;
}

export function AddToPlaylistModal({
  track,
  playlists,
  onClose,
  onAdd,
  onCreateNew,
}: AddToPlaylistModalProps) {
  return (
    <div className="fixed inset-0 z-[70] flex items-center justify-center p-4 bg-black/65">
      <div className="rx-glass w-full max-w-sm rounded-2xl p-5 space-y-3">
        <div className="flex items-center justify-between">
          <div className="min-w-0 pr-2">
            <h3 className="text-base font-bold">Add to playlist</h3>
            <p className="text-xs truncate" style={{ color: 'var(--rx-muted)' }}>
              {track.title} · {track.artist}
            </p>
          </div>
          <button
            onClick={onClose}
            className="p-1.5 rounded-lg hover:bg-white/10 cursor-pointer"
            style={{ color: 'var(--rx-muted)' }}
          >
            <X size={18} />
          </button>
        </div>

        <button
          onClick={onCreateNew}
          className="w-full py-2.5 px-3 rounded-xl text-sm font-semibold cursor-pointer text-left flex items-center gap-2"
          style={{
            background: 'rgba(104, 220, 146, 0.14)',
            color: 'var(--rx-accent)',
          }}
        >
          + Create new playlist
        </button>

        <div className="max-h-64 overflow-y-auto space-y-1">
          {playlists.map((pl) => {
            const exists = pl.trackIds.includes(track.id);
            return (
              <button
                key={pl.id}
                onClick={() => onAdd(pl.id)}
                className="w-full flex items-center justify-between px-3 py-2.5 rounded-xl text-sm hover:bg-white/10 cursor-pointer"
              >
                <span className="truncate font-medium">{pl.name}</span>
                <span
                  className="text-xs shrink-0 ml-2"
                  style={{ color: exists ? 'var(--rx-accent)' : 'var(--rx-muted)' }}
                >
                  {exists ? 'Added' : `${pl.trackIds.length} songs`}
                </span>
              </button>
            );
          })}
        </div>
      </div>
    </div>
  );
}

interface AddTracksModalProps {
  playlist: Playlist;
  allTracks: Track[];
  onClose: () => void;
  onToggleTrack: (track: Track) => void;
}

export function AddTracksModal({
  playlist,
  allTracks,
  onClose,
  onToggleTrack,
}: AddTracksModalProps) {
  const [filter, setFilter] = useState('');
  const filtered = allTracks.filter(
    (t) =>
      !filter.trim() ||
      `${t.title} ${t.artist} ${t.album}`
        .toLowerCase()
        .includes(filter.toLowerCase())
  );
  return (
    <div className="fixed inset-0 z-[70] flex items-center justify-center p-4 bg-black/65">
      <div className="rx-glass w-full max-w-lg rounded-2xl p-5 space-y-3">
        <div className="flex items-center justify-between">
          <h3 className="text-base font-bold">Add tracks to {playlist.name}</h3>
          <button
            onClick={onClose}
            className="p-1.5 rounded-lg hover:bg-white/10 cursor-pointer"
            style={{ color: 'var(--rx-muted)' }}
          >
            <X size={18} />
          </button>
        </div>
        <input
          value={filter}
          onChange={(e) => setFilter(e.target.value)}
          placeholder="Filter songs…"
          className="w-full px-3.5 py-2 rounded-xl text-sm outline-none"
          style={{
            background: 'var(--rx-card)',
            border: '1px solid var(--rx-rim)',
            color: 'var(--rx-text)',
          }}
        />
        <div className="max-h-72 overflow-y-auto space-y-1">
          {filtered.map((t) => {
            const added = playlist.trackIds.includes(t.id);
            return (
              <div
                key={t.id}
                className="flex items-center gap-3 p-2 rounded-xl hover:bg-white/5"
              >
                <img
                  src={t.cover}
                  alt={t.title}
                  className="w-10 h-10 rounded-lg object-cover shrink-0"
                />
                <div className="flex-1 min-w-0">
                  <div className="text-sm font-medium truncate">{t.title}</div>
                  <div className="text-xs truncate" style={{ color: 'var(--rx-muted)' }}>
                    {t.artist}
                  </div>
                </div>
                <button
                  onClick={() => onToggleTrack(t)}
                  className="px-3 py-1 rounded-lg text-xs font-semibold cursor-pointer"
                  style={{
                    background: added ? 'var(--rx-card)' : 'var(--rx-accent)',
                    color: added ? 'var(--rx-muted)' : 'var(--rx-accent-ink)',
                    border: added ? '1px solid var(--rx-rim)' : 'none',
                  }}
                >
                  {added ? 'Remove' : 'Add'}
                </button>
              </div>
            );
          })}
        </div>
      </div>
    </div>
  );
}

interface QueueDrawerProps {
  queue: Track[];
  currentIndex: number;
  isPlaying: boolean;
  songRadioAutoplay?: boolean;
  onToggleSongRadio?: () => void;
  onStartRadio?: () => void;
  onClose: () => void;
  onSelect: (index: number) => void;
  onMove: (index: number, delta: -1 | 1) => void;
  onRemove: (index: number) => void;
  onClearUpcoming: () => void;
}

export function QueueDrawer({
  queue,
  currentIndex,
  isPlaying,
  songRadioAutoplay = true,
  onToggleSongRadio,
  onStartRadio,
  onClose,
  onSelect,
  onMove,
  onRemove,
  onClearUpcoming,
}: QueueDrawerProps) {
  const current = queue[currentIndex];
  const upcoming = queue.slice(currentIndex + 1);
  return (
    <aside
      className="rx-player-side relative isolate overflow-hidden w-80 max-w-full h-full flex flex-col shrink-0 z-20"
      style={{ borderTop: 'none', borderRight: 'none', borderBottom: 'none' }}
    >
      {current && <LiveCover src={current.cover} />}
      <div
        className="px-4 py-3.5 flex items-center justify-between shrink-0"
        style={{ borderBottom: '1px solid var(--rx-rim-soft)' }}
      >
        <div className="min-w-0">
          <div className="flex items-center gap-2 font-bold text-sm">
            <ListMusic size={17} style={{ color: 'var(--rx-accent)' }} />
            <span>Queue</span>
          </div>
          <div className="text-[11px] mt-0.5" style={{ color: 'var(--rx-muted)' }}>
            {upcoming.length} {upcoming.length === 1 ? 'track' : 'tracks'} in queue
          </div>
        </div>
        <div className="flex items-center gap-1">
          {upcoming.length > 0 && (
            <button
              onClick={onClearUpcoming}
              className="text-xs px-2 py-1 rounded-lg hover:bg-white/10 cursor-pointer"
              style={{ color: 'var(--rx-muted)' }}
            >
              Clear
            </button>
          )}
          <button
            onClick={onClose}
            className="p-1.5 rounded-lg hover:bg-white/10 cursor-pointer"
            style={{ color: 'var(--rx-muted)' }}
            aria-label="Close queue"
          >
            <X size={17} />
          </button>
        </div>
      </div>

      <div className="flex-1 overflow-y-auto p-3.5 space-y-5">
        {current && (
          <div>
            <div
              className="text-[11px] font-bold uppercase tracking-[0.09em] px-1 mb-2"
              style={{ color: 'var(--rx-muted)' }}
            >
              Now Playing
            </div>
            <div className="rx-now-card flex items-center gap-3 p-2.5 rounded-2xl">
              <img
                src={current.cover}
                alt={current.title}
                className="w-11 h-11 rounded-[10px] object-cover shrink-0"
              />
              <div className="min-w-0 flex-1">
                <div
                  className="text-sm font-semibold truncate"
                  style={{ color: 'var(--rx-text)' }}
                >
                  {current.title}
                </div>
                <div className="text-xs truncate" style={{ color: 'var(--rx-muted)' }}>
                  {current.artist}
                </div>
              </div>
              {isPlaying ? (
                <div className="flex items-end gap-[2px] h-3.5 pr-1 shrink-0" aria-label="Playing">
                  <span className="rx-eq-bar" style={{ animationDelay: '0ms' }} />
                  <span className="rx-eq-bar" style={{ animationDelay: '180ms' }} />
                  <span className="rx-eq-bar" style={{ animationDelay: '360ms' }} />
                </div>
              ) : (
                <span className="text-[11px] font-semibold pr-1 shrink-0" style={{ color: 'var(--rx-muted)' }}>
                  Paused
                </span>
              )}
            </div>
          </div>
        )}

        <div>
          <div
            className="text-[11px] font-bold uppercase tracking-[0.09em] px-1 mb-2"
            style={{ color: 'var(--rx-muted)' }}
          >
            Next Up
          </div>
          {upcoming.length === 0 ? (
            <div className="px-1 py-4 text-xs" style={{ color: 'var(--rx-muted)' }}>
              Add songs from Home or Search to build your queue.
            </div>
          ) : (
            <div className="space-y-1">
              {upcoming.map((track, offset) => {
                const idx = currentIndex + 1 + offset;
                return (
                  <div
                    key={`${track.id}-${idx}`}
                    className="group flex items-center gap-2.5 px-2 py-2 rounded-xl hover:bg-white/10 cursor-pointer transition-colors"
                    onClick={() => onSelect(idx)}
                  >
                    <img
                      src={track.cover}
                      alt={track.title}
                      className="w-10 h-10 rounded-[10px] object-cover shrink-0"
                    />
                    <div className="min-w-0 flex-1">
                      <div className="text-xs font-semibold truncate" style={{ color: 'var(--rx-text)' }}>
                        {track.title}
                      </div>
                      <div className="text-[11px] truncate" style={{ color: 'var(--rx-muted)' }}>
                        {track.artist}
                      </div>
                    </div>
                    <div
                      className="flex items-center gap-0.5 shrink-0 opacity-60 group-hover:opacity-100 transition-opacity"
                      onClick={(e) => e.stopPropagation()}
                    >
                      <button
                        onClick={() => onMove(idx, -1)}
                        disabled={offset === 0}
                        className="p-1 rounded hover:bg-white/10 disabled:opacity-25 cursor-pointer"
                        style={{ color: 'var(--rx-muted)' }}
                        aria-label="Move up"
                      >
                        <ArrowUp size={13} />
                      </button>
                      <button
                        onClick={() => onMove(idx, 1)}
                        disabled={offset === upcoming.length - 1}
                        className="p-1 rounded hover:bg-white/10 disabled:opacity-25 cursor-pointer"
                        style={{ color: 'var(--rx-muted)' }}
                        aria-label="Move down"
                      >
                        <ArrowDown size={13} />
                      </button>
                      <button
                        onClick={() => onRemove(idx)}
                        className="p-1 rounded hover:bg-red-500/15 cursor-pointer"
                        style={{ color: 'var(--rx-muted)' }}
                        aria-label="Remove from queue"
                      >
                        <Trash2 size={13} />
                      </button>
                    </div>
                  </div>
                );
              })}
            </div>
          )}
        </div>
      </div>

      {(onToggleSongRadio || onStartRadio) && (
        <div
          className="px-3.5 py-3 flex items-center justify-between gap-2 text-xs shrink-0"
          style={{ borderTop: '1px solid var(--rx-rim-soft)' }}
        >
          {onToggleSongRadio && (
            <button
              onClick={onToggleSongRadio}
              className="inline-flex items-center gap-1.5 font-semibold cursor-pointer"
              style={{ color: songRadioAutoplay ? 'var(--rx-accent)' : 'var(--rx-muted)' }}
            >
              <Radio size={14} />
              Autoplay Radio: {songRadioAutoplay ? 'On' : 'Off'}
            </button>
          )}
          {onStartRadio && current && (
            <button
              onClick={onStartRadio}
              className="px-2.5 py-1 rounded-lg font-semibold cursor-pointer hover:bg-white/10"
              style={{ background: 'var(--rx-card)', border: '1px solid var(--rx-rim-soft)' }}
            >
              Mix now
            </button>
          )}
        </div>
      )}
    </aside>
  );
}

interface LyricsPanelProps {
  track: Track | null;
  currentTime: number;
  savedLyrics: SavedLyrics | null;
  onSaveLyrics: (trackId: string, lyrics: SavedLyrics) => void;
  onSeek: (time: number) => void;
  onClose?: () => void;
  embedded?: boolean;
}

const LYRIC_FONT_SIZES: Record<LyricTextSize, { active: number; normal: number; label: string }> = {
  sm: { active: 15, normal: 12, label: 'S' },
  md: { active: 17, normal: 14, label: 'M' },
  lg: { active: 21, normal: 16, label: 'L' },
  xl: { active: 25, normal: 18, label: 'XL' },
};

export function LyricsPanel({
  track,
  currentTime,
  savedLyrics,
  onSaveLyrics,
  onSeek,
  onClose,
  embedded = false,
}: LyricsPanelProps) {
  const [loading, setLoading] = useState(false);
  const [editing, setEditing] = useState(false);
  const [draft, setDraft] = useState('');
  const [textSize, setTextSize] = useState<LyricTextSize>('md');
  const activeLineRef = useRef<HTMLButtonElement>(null);
  const previousLyrics = useRef<SavedLyrics['synced']>();
  const importRef = useRef<HTMLInputElement>(null);

  useEffect(() => {
    setEditing(false);
    if (!track || savedLyrics) {
      setLoading(false);
      return;
    }
    let active = true;
    setLoading(true);
    fetchLyrics(track).then((found) => {
      if (!active) return;
      setLoading(false);
      if (found) onSaveLyrics(track.id, found);
    });
    return () => {
      active = false;
    };
  }, [track?.id, savedLyrics, onSaveLyrics]);

  const synced = savedLyrics?.synced;
  const activeIdx = synced
    ? synced.reduce((acc, line, i) => (line.time <= currentTime ? i : acc), -1)
    : -1;

  useLayoutEffect(() => {
    const line = activeLineRef.current;
    const pane = line?.closest<HTMLElement>('.rx-lyrics-scroll');
    const initial = previousLyrics.current !== synced;
    previousLyrics.current = line ? synced : undefined;
    if (!line || !pane || !synced) return;

    const reduced = window.matchMedia('(prefers-reduced-motion: reduce)');
    const still = initial || reduced.matches || pane.closest('.tier-reduce, .tier-performance');
    const interval = (synced[activeIdx + 1]?.time - synced[activeIdx]?.time) * 1000;
    const duration = Number.isFinite(interval) ? Math.min(560, interval * 0.8) : 560;
    let frame = 0;
    const stop = () => cancelAnimationFrame(frame);
    const center = (animate: boolean) => {
      stop();
      // Measure the stationary button. Only the text inside it scales.
      const rect = line.getBoundingClientRect();
      const start = pane.scrollTop;
      const delta = rect.top - pane.getBoundingClientRect().top + (rect.height - pane.clientHeight) / 2;
      if (!animate || duration <= 0 || Math.abs(delta) < 1) {
        pane.scrollTop = start + delta;
        return;
      }
      const started = performance.now();
      const step = (now: number) => {
        const t = Math.max(0, Math.min(1, (now - started) / duration));
        pane.scrollTop = start + delta * t * t * (3 - 2 * t);
        if (t < 1) frame = requestAnimationFrame(step);
      };
      frame = requestAnimationFrame(step);
    };

    center(!still);
    // Recenter after a resize or a font change, without animating the initial
    // ResizeObserver notification or interrupting an in-progress line change.
    let measured = false;
    const observer = new ResizeObserver(() => {
      if (measured) center(false);
      measured = true;
    });
    observer.observe(pane);
    observer.observe(line.parentElement!);
    const settle = () => center(false);
    reduced.addEventListener('change', settle);
    pane.addEventListener('wheel', stop, { passive: true });
    pane.addEventListener('pointerdown', stop);
    return () => {
      stop();
      observer.disconnect();
      reduced.removeEventListener('change', settle);
      pane.removeEventListener('wheel', stop);
      pane.removeEventListener('pointerdown', stop);
    };
  }, [activeIdx, textSize, synced, editing, loading]);

  const cycleSize = () => {
    const order: LyricTextSize[] = ['sm', 'md', 'lg', 'xl'];
    setTextSize((cur) => order[(order.indexOf(cur) + 1) % order.length]);
  };
  const fs = LYRIC_FONT_SIZES[textSize];

  const handleImportFile = (e: React.ChangeEvent<HTMLInputElement>) => {
    const file = e.target.files?.[0];
    e.target.value = '';
    if (!file || !track) return;
    file.text().then((raw) => {
      const parsed = parseLrc(raw);
      onSaveLyrics(track.id, {
        plain: raw,
        synced: parsed.length > 0 ? parsed : undefined,
        source: parsed.length > 0 ? `Imported LRC` : 'Imported Text',
      });
      setEditing(false);
    });
  };

  const content = (
    <div className="flex flex-col h-full">
      <input
        ref={importRef}
        type="file"
        accept=".lrc,.txt,text/plain"
        className="hidden"
        onChange={handleImportFile}
      />
      <div
        className="px-4 py-3.5 flex items-center justify-between shrink-0 gap-2"
        style={{ borderBottom: '1px solid var(--rx-rim-soft)' }}
      >
        <div className="flex items-center gap-2 font-bold text-sm min-w-0">
          <Mic2 size={17} style={{ color: 'var(--rx-accent)' }} className="shrink-0" />
          <span>Lyrics</span>
          {savedLyrics?.source && (
            <span
              className="text-[10px] font-normal px-1.5 py-0.5 rounded truncate"
              style={{
                background: 'var(--rx-card)',
                color: 'var(--rx-muted)',
              }}
            >
              {savedLyrics.source}
            </span>
          )}
        </div>
        <div className="flex items-center gap-0.5 shrink-0">
          <button
            onClick={cycleSize}
            title={`Text size: ${fs.label}`}
            className="text-[11px] font-bold px-2 py-1 rounded-lg hover:bg-white/10 cursor-pointer"
            style={{ color: 'var(--rx-muted)' }}
          >
            A·{fs.label}
          </button>
          {track && (
            <button
              onClick={() => importRef.current?.click()}
              title="Import .lrc or .txt lyrics"
              className="p-1.5 rounded-lg hover:bg-white/10 cursor-pointer"
              style={{ color: 'var(--rx-muted)' }}
            >
              <Upload size={14} />
            </button>
          )}
          {track && savedLyrics && (
            <button
              onClick={() => exportLyricsLrc(track, savedLyrics)}
              title="Export .lrc lyrics"
              className="p-1.5 rounded-lg hover:bg-white/10 cursor-pointer"
              style={{ color: 'var(--rx-muted)' }}
            >
              <Download size={14} />
            </button>
          )}
          {track && (
            <button
              onClick={() => {
                setDraft(savedLyrics?.plain ?? '');
                setEditing((v) => !v);
              }}
              className="text-xs px-2 py-1 rounded-lg hover:bg-white/10 cursor-pointer"
              style={{ color: 'var(--rx-muted)' }}
            >
              {editing ? 'Cancel' : 'Edit'}
            </button>
          )}
          {onClose && (
            <button
              onClick={onClose}
              className="p-1 rounded-lg hover:bg-white/10 cursor-pointer"
              style={{ color: 'var(--rx-muted)' }}
              aria-label="Close lyrics"
            >
              <X size={17} />
            </button>
          )}
        </div>
      </div>

      <div className="rx-lyrics-scroll flex-1 overflow-y-auto p-4">
        {!track ? (
          <div className="text-xs" style={{ color: 'var(--rx-muted)' }}>
            Play a song to view synced or local lyrics.
          </div>
        ) : editing ? (
          <div className="space-y-3">
            <textarea
              value={draft}
              onChange={(e) => setDraft(e.target.value)}
              rows={12}
              placeholder="Paste plain lyrics or [mm:ss.xx] LRC lines…"
              className="w-full rounded-xl p-3 text-xs outline-none resize-none"
              style={{
                background: 'var(--rx-card)',
                border: '1px solid var(--rx-rim)',
                color: 'var(--rx-text)',
              }}
            />
            <button
              onClick={() => {
                const parsed = parseLrc(draft);
                onSaveLyrics(track.id, {
                  plain: draft,
                  synced: parsed.length > 0 ? parsed : undefined,
                  source: parsed.length > 0 ? 'Local LRC' : 'Local',
                });
                setEditing(false);
              }}
              className="px-4 py-2 rounded-xl text-xs font-bold cursor-pointer"
              style={{
                background: 'var(--rx-accent)',
                color: 'var(--rx-accent-ink)',
              }}
            >
              Save lyrics
            </button>
          </div>
        ) : loading ? (
          <div className="text-xs" style={{ color: 'var(--rx-muted)' }}>
            Looking up lyrics on LRCLIB…
          </div>
        ) : synced && synced.length > 0 ? (
          <div className="rx-lyric-lines space-y-3" style={{
            fontSize: fs.active,
            '--lyric-scale': fs.normal / fs.active,
          } as React.CSSProperties}>
            {synced.map((line, i) => {
              const isActive = i === activeIdx;
              return (
                <button
                  key={`${line.time}-${i}`}
                  ref={i === Math.max(0, activeIdx) ? activeLineRef : undefined}
                  onClick={() => onSeek(line.time)}
                  aria-current={isActive ? 'true' : undefined}
                  className="rx-lyric-line block w-full text-left cursor-pointer px-2 py-1"
                  style={{
                    '--line-blur': activeIdx < 0 ? '0px' : Math.min(3, Math.abs(i - activeIdx) * 0.75) + 'px',
                  } as React.CSSProperties}
                >
                  <span>{line.text}</span>
                </button>
              );
            })}
          </div>
        ) : savedLyrics?.plain ? (
          <pre
            className="whitespace-pre-wrap leading-relaxed font-sans"
            style={{ color: 'var(--rx-text)', fontSize: fs.normal }}
          >
            {savedLyrics.plain}
          </pre>
        ) : (
          <div className="space-y-2 text-xs" style={{ color: 'var(--rx-muted)' }}>
            <p>No lyrics found for “{track.title}”.</p>
            <button
              onClick={() => {
                setDraft('');
                setEditing(true);
              }}
              className="underline cursor-pointer"
              style={{ color: 'var(--rx-accent)' }}
            >
              Paste plain or LRC lyrics
            </button>
          </div>
        )}
      </div>
    </div>
  );

  if (embedded) return content;

  return (
    <aside
      className="rx-glass rx-lyrics-drawer relative isolate overflow-hidden w-80 max-w-full h-full flex flex-col shrink-0 z-20"
      style={{ borderTop: 'none', borderRight: 'none', borderBottom: 'none' }}
    >
      {track && <LiveCover src={track.cover} />}
      {content}
    </aside>
  );
}

function LiveCover({ src }: { src: string }) {
  return <div key={src} aria-hidden="true" className="rx-cover-wash pointer-events-none absolute inset-0 overflow-hidden">
    <img src={src} alt="" className="w-full h-full object-cover" />
  </div>;
}

interface FullscreenPlayerProps {
  track: Track;
  isPlaying: boolean;
  currentTime: number;
  duration: number;
  shuffleActive: boolean;
  repeatMode: RepeatMode;
  isLiked: boolean;
  queue: Track[];
  currentIndex: number;
  savedLyrics: SavedLyrics | null;
  onSaveLyrics: (trackId: string, lyrics: SavedLyrics) => void;
  onClose: () => void;
  onPlayPause: () => void;
  onNext: () => void;
  onPrevious: () => void;
  onShuffle: () => void;
  onRepeat: () => void;
  onSeek: (time: number) => void;
  onToggleLike: () => void;
  onSelectQueue: (idx: number) => void;
  onMoveQueue: (idx: number, delta: -1 | 1) => void;
  onRemoveQueue: (idx: number) => void;
  onClearUpcoming: () => void;
  onAddToPlaylist?: () => void;
  onOpenOptions?: () => void;
  onOpenAudioControls?: () => void;
}

export function FullscreenPlayer({
  track,
  isPlaying,
  currentTime,
  duration,
  shuffleActive,
  repeatMode,
  isLiked,
  queue,
  currentIndex,
  savedLyrics,
  onSaveLyrics,
  onClose,
  onPlayPause,
  onNext,
  onPrevious,
  onShuffle,
  onRepeat,
  onSeek,
  onToggleLike,
  onSelectQueue,
  onMoveQueue,
  onRemoveQueue,
  onClearUpcoming,
  onAddToPlaylist,
  onOpenOptions,
  onOpenAudioControls,
}: FullscreenPlayerProps) {
  const [sideTab, setSideTab] = useState<'queue' | 'lyrics'>('queue');
  const [mobilePanel, setMobilePanel] = useState<'queue' | 'lyrics' | null>(null);
  const effDur = duration > 0 ? duration : track.duration;
  const pct = effDur > 0 ? Math.min(100, (currentTime / effDur) * 100) : 0;
  const current = queue[currentIndex] ?? track;
  const upcoming = queue.slice(currentIndex + 1);

  const queueContent = (
    <div className="h-full overflow-y-auto px-4 pb-4 pt-1 space-y-4">
      <div className="flex items-center justify-between">
        <span className="text-xs" style={{ color: 'var(--rx-muted)' }}>
          {upcoming.length} {upcoming.length === 1 ? 'track' : 'tracks'} in queue
        </span>
        {upcoming.length > 0 && (
          <button
            onClick={onClearUpcoming}
            className="text-xs px-2 py-1 rounded-lg hover:bg-white/10 cursor-pointer"
            style={{ color: 'var(--rx-muted)' }}
          >
            Clear
          </button>
        )}
      </div>

      <div>
        <div
          className="text-[11px] font-bold uppercase tracking-[0.09em] px-1 mb-2"
          style={{ color: 'var(--rx-muted)' }}
        >
          Now Playing
        </div>
        <div className="rx-now-card flex items-center gap-3 p-2.5 rounded-2xl">
          <img
            src={current.cover}
            alt={current.title}
            className="w-11 h-11 rounded-[10px] object-cover shrink-0"
          />
          <div className="min-w-0 flex-1">
            <div className="text-sm font-semibold truncate" style={{ color: 'var(--rx-text)' }}>
              {current.title}
            </div>
            <div className="text-xs truncate" style={{ color: 'var(--rx-muted)' }}>
              {current.artist}
            </div>
          </div>
          {isPlaying ? (
            <div className="flex items-end gap-[2px] h-3.5 pr-1 shrink-0" aria-label="Playing">
              <span className="rx-eq-bar" style={{ animationDelay: '0ms' }} />
              <span className="rx-eq-bar" style={{ animationDelay: '180ms' }} />
              <span className="rx-eq-bar" style={{ animationDelay: '360ms' }} />
            </div>
          ) : (
            <span className="text-[11px] font-semibold pr-1 shrink-0" style={{ color: 'var(--rx-muted)' }}>
              Paused
            </span>
          )}
        </div>
      </div>

      <div>
        <div
          className="text-[11px] font-bold uppercase tracking-[0.09em] px-1 mb-2"
          style={{ color: 'var(--rx-muted)' }}
        >
          Next Up
        </div>
        {upcoming.length === 0 ? (
          <div className="px-1 py-3 text-xs" style={{ color: 'var(--rx-muted)' }}>
            No upcoming tracks.
          </div>
        ) : (
          <div className="space-y-1">
            {upcoming.map((t, offset) => {
              const i = currentIndex + 1 + offset;
              return (
                <div
                  key={`${t.id}-${i}`}
                  onClick={() => onSelectQueue(i)}
                  className="group flex items-center gap-3 p-2 rounded-xl cursor-pointer hover:bg-white/10 transition-colors"
                >
                  <img
                    src={t.cover}
                    alt={t.title}
                    className="w-10 h-10 rounded-[10px] object-cover shrink-0"
                  />
                  <div className="min-w-0 flex-1">
                    <div className="text-sm font-semibold truncate" style={{ color: 'var(--rx-text)' }}>
                      {t.title}
                    </div>
                    <div className="text-xs truncate" style={{ color: 'var(--rx-muted)' }}>
                      {t.artist}
                    </div>
                  </div>
                  <div
                    className="flex gap-0.5 opacity-60 group-hover:opacity-100 transition-opacity"
                    onClick={(e) => e.stopPropagation()}
                  >
                    <button
                      aria-label="Move up"
                      disabled={offset === 0}
                      onClick={() => onMoveQueue(i, -1)}
                      className="p-1 hover:bg-white/10 rounded cursor-pointer disabled:opacity-25"
                      style={{ color: 'var(--rx-muted)' }}
                    >
                      <ArrowUp size={13} />
                    </button>
                    <button
                      aria-label="Move down"
                      disabled={offset === upcoming.length - 1}
                      onClick={() => onMoveQueue(i, 1)}
                      className="p-1 hover:bg-white/10 rounded cursor-pointer disabled:opacity-25"
                      style={{ color: 'var(--rx-muted)' }}
                    >
                      <ArrowDown size={13} />
                    </button>
                    <button
                      aria-label="Remove from queue"
                      onClick={() => onRemoveQueue(i)}
                      className="p-1 hover:bg-red-500/20 rounded cursor-pointer"
                      style={{ color: 'var(--rx-muted)' }}
                    >
                      <Trash2 size={13} />
                    </button>
                  </div>
                </div>
              );
            })}
          </div>
        )}
      </div>
    </div>
  );

  return (
    <div
      className="fixed inset-0 z-[60] flex flex-col overflow-hidden"
      style={{ background: 'var(--rx-canvas)', color: 'var(--rx-text)' }}
    >
      <LiveCover src={track.cover} />
      <div className="rx-player-scrim absolute inset-0 pointer-events-none" />

      {/* Desktop Top Bar */}
      <div className="relative z-10 hidden lg:flex items-center justify-between px-6 py-4">
        <button
          onClick={onClose}
          className="rx-player-circle-btn w-10 h-10 rounded-full flex items-center justify-center cursor-pointer"
          title="Close Now Playing"
          aria-label="Close Now Playing"
        >
          <ArrowDown size={19} />
        </button>
        <div className="text-sm font-medium tracking-wide opacity-90">
          Now Playing
        </div>
        <button
          onClick={onToggleLike}
          className="rx-player-circle-btn w-10 h-10 rounded-full flex items-center justify-center cursor-pointer"
          title={isLiked ? 'Unlike song' : 'Like song'}
          aria-label={isLiked ? 'Unlike song' : 'Like song'}
        >
          <Heart size={18} fill={isLiked ? 'currentColor' : 'none'} />
        </button>
      </div>

      {/* Main Content */}
      <div className="relative z-10 flex-1 overflow-y-auto px-4 sm:px-6 pb-8 pt-3 lg:pt-0 grid grid-cols-1 lg:grid-cols-2 gap-6 lg:gap-10 items-center max-w-6xl w-full mx-auto">
        {/* Left: f05 Player */}
        <div className="flex flex-col w-full max-w-[440px] mx-auto">
          <div
            className="relative w-full aspect-square rounded-[24px] overflow-hidden shadow-2xl mb-6 transition-transform duration-500"
            style={{ transform: isPlaying ? 'scale(1)' : 'scale(0.95)' }}
          >
            <img
              src={track.cover}
              alt={track.title}
              className="w-full h-full object-cover"
            />
            {/* Mobile overlaid header */}
            <div className="lg:hidden absolute top-0 inset-x-0 h-20 bg-gradient-to-b from-black/50 to-transparent pointer-events-none" />
            <div className="lg:hidden absolute top-2.5 inset-x-2.5 flex items-center justify-between">
              <button
                onClick={onClose}
                className="rx-player-cover-btn w-10 h-10 rounded-full flex items-center justify-center cursor-pointer"
                title="Minimize Now Playing"
                aria-label="Minimize Now Playing"
              >
                <ArrowDown size={19} />
              </button>
              <span className="rx-player-cover-title text-[15px] font-medium">
                Now Playing
              </span>
              <button
                onClick={onToggleLike}
                className="rx-player-cover-btn w-10 h-10 rounded-full flex items-center justify-center cursor-pointer"
                title={isLiked ? 'Unlike song' : 'Like song'}
                aria-label={isLiked ? 'Unlike song' : 'Like song'}
              >
                <Heart size={18} fill={isLiked ? 'currentColor' : 'none'} />
              </button>
            </div>
          </div>

          {/* Title + Artist + Options */}
          <div className="flex items-center justify-between gap-3 px-1">
            <div className="min-w-0 flex-1">
              <h2 className="text-2xl font-semibold tracking-tight truncate">
                {track.title}
              </h2>
              <p
                className="text-[15px] mt-0.5 truncate"
                style={{ opacity: 0.76 }}
              >
                {track.artist}
              </p>
            </div>
            <button
              onClick={onOpenOptions}
              disabled={!onOpenOptions}
              className="rx-player-circle-btn w-10 h-10 rounded-full flex items-center justify-center shrink-0 cursor-pointer disabled:opacity-40"
              title="Track options"
              aria-label="Track options"
            >
              <MoreVertical size={19} />
            </button>
          </div>

          {/* Seek Bar + 3-col Metadata */}
          <div className="w-full mt-5 px-1">
            <input
              type="range"
              min={0}
              max={Math.max(1, effDur)}
              step={0.1}
              value={Math.min(currentTime, Math.max(1, effDur))}
              onChange={(e) => onSeek(Number(e.target.value))}
              aria-label="Seek position"
              className="rx-player-slider w-full"
              style={{
                background: `linear-gradient(to right, var(--rx-text) 0%, var(--rx-text) ${pct}%, var(--rx-track-bg) ${pct}%, var(--rx-track-bg) 100%)`,
              }}
            />
            <div className="flex items-center justify-between text-[12.5px] mt-2 tabular-nums">
              <span style={{ opacity: 0.72 }}>{formatTime(currentTime)}</span>
              <span className="font-medium" style={{ opacity: 0.84 }}>
                {track.formatLabel || 'Standard'}
              </span>
              <span style={{ opacity: 0.72 }}>
                {effDur > 0 ? formatTime(effDur) : '--:--'}
              </span>
            </div>
          </div>

          {/* Transport Controls */}
          <div className="flex items-center justify-center gap-8 mt-6">
            <button
              onClick={onPrevious}
              className="p-2 cursor-pointer transition-opacity hover:opacity-80"
              style={{ color: 'var(--rx-text)' }}
              aria-label="Previous track"
            >
              <Rewind size={34} fill="currentColor" strokeWidth={0} />
            </button>
            <button
              onClick={onPlayPause}
              className="w-[76px] h-[76px] rounded-full flex items-center justify-center cursor-pointer shadow-xl hover:scale-105 transition-transform"
              style={{
                background: 'var(--rx-text)',
                color: 'var(--rx-canvas)',
              }}
              aria-label={isPlaying ? 'Pause' : 'Play'}
            >
              {isPlaying ? (
                <Pause size={32} fill="currentColor" strokeWidth={0} />
              ) : (
                <Play size={32} fill="currentColor" strokeWidth={0} className="ml-1" />
              )}
            </button>
            <button
              onClick={onNext}
              className="p-2 cursor-pointer transition-opacity hover:opacity-80"
              style={{ color: 'var(--rx-text)' }}
              aria-label="Next track"
            >
              <FastForward size={34} fill="currentColor" strokeWidth={0} />
            </button>
          </div>

          {/* 4 Circular Utility Buttons */}
          <div className="flex items-center justify-center gap-4 mt-7">
            <button
              onClick={() => {
                setSideTab('lyrics');
                setMobilePanel((p) => (p === 'lyrics' ? null : 'lyrics'));
              }}
              className="rx-player-circle-btn w-[50px] h-[50px] rounded-full flex items-center justify-center cursor-pointer"
              title="Lyrics"
              aria-label="Lyrics"
            >
              <MessageSquareQuote size={20} />
            </button>
            <button
              onClick={onAddToPlaylist}
              disabled={!onAddToPlaylist}
              className="rx-player-circle-btn w-[50px] h-[50px] rounded-full flex items-center justify-center cursor-pointer disabled:opacity-40"
              title="Add to playlist"
              aria-label="Add to playlist"
            >
              <Plus size={23} />
            </button>
            <button
              onClick={() => {
                setSideTab('queue');
                setMobilePanel((p) => (p === 'queue' ? null : 'queue'));
              }}
              className="rx-player-circle-btn w-[50px] h-[50px] rounded-full flex items-center justify-center cursor-pointer"
              title="Playback queue"
              aria-label="Playback queue"
            >
              <List size={21} />
            </button>
            <button
              onClick={onOpenAudioControls}
              disabled={!onOpenAudioControls}
              className="rx-player-circle-btn w-[50px] h-[50px] rounded-full flex items-center justify-center cursor-pointer disabled:opacity-40"
              title="Audio controls"
              aria-label="Audio controls"
            >
              <SlidersHorizontal size={20} />
            </button>
          </div>

          {/* Subtle Shuffle / Repeat row on desktop */}
          <div className="hidden lg:flex items-center justify-center gap-4 mt-4">
            <button
              onClick={onShuffle}
              className="p-2 rounded-full hover:bg-white/10 cursor-pointer"
              style={{ color: shuffleActive ? 'var(--rx-accent)' : 'var(--rx-muted)' }}
              aria-label="Toggle shuffle"
            >
              <Shuffle size={17} />
            </button>
            <button
              onClick={onRepeat}
              className="p-2 rounded-full hover:bg-white/10 cursor-pointer"
              style={{ color: repeatMode !== 'off' ? 'var(--rx-accent)' : 'var(--rx-muted)' }}
              aria-label={`Repeat: ${repeatMode}`}
            >
              {repeatMode === 'one' ? <Repeat1 size={17} /> : <Repeat size={17} />}
            </button>
          </div>
        </div>

        {/* Right: Frosted Queue / Lyrics Side Panel (desktop always visible, mobile toggled) */}
        <div
          className={`${mobilePanel ? 'flex' : 'hidden lg:flex'} rx-player-side rounded-[24px] h-[460px] lg:h-[540px] flex-col overflow-hidden`}
        >
          <div className="px-4 pt-3.5 pb-2 shrink-0">
            <div className="rx-seg-track flex p-1 rounded-full">
              {(['queue', 'lyrics'] as const).map((tab) => {
                const active = (mobilePanel ?? sideTab) === tab;
                return (
                  <button
                    key={tab}
                    onClick={() => {
                      setSideTab(tab);
                      if (mobilePanel) setMobilePanel(tab);
                    }}
                    className={`flex-1 py-2 rounded-full text-[13px] capitalize cursor-pointer transition-all ${
                      active ? 'rx-seg-active font-bold' : 'font-medium'
                    }`}
                    style={active ? undefined : { color: 'var(--rx-muted)' }}
                  >
                    {tab}
                  </button>
                );
              })}
            </div>
          </div>
          <div className="flex-1 overflow-hidden">
            {(mobilePanel ?? sideTab) === 'lyrics' ? (
              <LyricsPanel
                embedded
                track={track}
                currentTime={currentTime}
                savedLyrics={savedLyrics}
                onSaveLyrics={onSaveLyrics}
                onSeek={onSeek}
              />
            ) : (
              queueContent
            )}
          </div>
        </div>
      </div>
    </div>
  );
}
