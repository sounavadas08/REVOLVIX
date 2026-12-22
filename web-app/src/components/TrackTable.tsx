import {
  Clock,
  Heart,
  ListPlus,
  MoreHorizontal,
  Pause,
  Play,
  Plus,
  ArrowUp,
  ArrowDown,
  Trash2,
} from 'lucide-react';
import type { PlaybackCheckpoint, Track } from '../types';
import { formatTime } from '../utils/format';

interface TrackTableProps {
  tracks: Track[];
  currentTrackId: string | null;
  isPlaying: boolean;
  likedIds: Set<string>;
  checkpoints?: Record<string, PlaybackCheckpoint>;
  showHeader?: boolean;
  onPlayTrack: (track: Track, index: number) => void;
  onToggleLike: (track: Track) => void;
  onAddToQueue: (track: Track) => void;
  onAddToPlaylist: (track: Track) => void;
  onOpenMenu?: (track: Track) => void;
  onRemoveFromList?: (index: number) => void;
  onMoveItem?: (index: number, delta: -1 | 1) => void;
  emptyLabel?: string;
}

export function TrackTable({
  tracks,
  currentTrackId,
  isPlaying,
  likedIds,
  checkpoints,
  showHeader = true,
  onPlayTrack,
  onToggleLike,
  onAddToQueue,
  onAddToPlaylist,
  onOpenMenu,
  onRemoveFromList,
  onMoveItem,
  emptyLabel = 'No tracks yet.',
}: TrackTableProps) {
  if (tracks.length === 0) {
    return (
      <div
        className="rounded-2xl p-10 text-center text-sm"
        style={{
          background: 'var(--rx-card)',
          border: '1px solid var(--rx-rim-soft)',
          color: 'var(--rx-muted)',
        }}
      >
        {emptyLabel}
      </div>
    );
  }

  return (
    <div
      className="rounded-2xl p-2 sm:p-3"
      style={{
        background: 'var(--rx-card)',
        border: '1px solid var(--rx-rim-soft)',
      }}
    >
      {showHeader && (
        <div
          className="hidden sm:flex items-center gap-4 px-3 py-2 text-xs font-semibold uppercase tracking-wider mb-1"
          style={{
            color: 'var(--rx-muted)',
            borderBottom: '1px solid var(--rx-rim-soft)',
          }}
        >
          <div className="w-8 text-center">#</div>
          <div className="w-11" />
          <div className="flex-1">Title</div>
          <div className="w-40 hidden lg:block">Album</div>
          <div className="w-32 text-right pr-2">Actions</div>
          <div className="w-12 flex justify-end">
            <Clock size={14} />
          </div>
        </div>
      )}

      <div className="space-y-0.5">
        {tracks.map((track, index) => {
          const active = currentTrackId === track.id;
          const liked = likedIds.has(track.id);
          const cp = checkpoints?.[track.id];
          const cpPct =
            cp && cp.durationSec > 0 && cp.positionSec > 5
              ? Math.min(98, (cp.positionSec / cp.durationSec) * 100)
              : 0;

          return (
            <div
              key={`${track.id}-${index}`}
              className="group flex items-center gap-3 sm:gap-4 px-2 sm:px-3 py-2 rounded-xl transition-colors hover:bg-white/5 cursor-pointer"
              style={{
                background: active ? 'rgba(104, 220, 146, 0.10)' : undefined,
              }}
              onClick={() => onPlayTrack(track, index)}
            >
              <div
                className="w-8 hidden sm:flex items-center justify-center text-sm shrink-0"
                style={{ color: 'var(--rx-muted)' }}
              >
                {active && isPlaying ? (
                  <div className="flex items-end gap-[2px] h-3.5 group-hover:hidden">
                    <span className="rx-eq-bar" style={{ animationDelay: '0ms' }} />
                    <span className="rx-eq-bar" style={{ animationDelay: '180ms' }} />
                    <span className="rx-eq-bar" style={{ animationDelay: '360ms' }} />
                  </div>
                ) : (
                  <span className="group-hover:hidden">{index + 1}</span>
                )}
                <span className="hidden group-hover:flex" style={{ color: 'var(--rx-text)' }}>
                  {active && isPlaying ? (
                    <Pause size={15} fill="currentColor" />
                  ) : (
                    <Play size={15} fill="currentColor" className="ml-0.5" />
                  )}
                </span>
              </div>

              <div className="relative w-11 h-11 rounded-lg overflow-hidden shrink-0">
                <img
                  src={track.cover}
                  alt={track.title}
                  className="w-full h-full object-cover"
                  loading="lazy"
                />
                {active && isPlaying && (
                  <div className="sm:hidden absolute inset-0 bg-black/50 flex items-center justify-center">
                    <div className="flex items-end gap-[2px] h-3.5">
                      <span className="rx-eq-bar" style={{ animationDelay: '0ms' }} />
                      <span className="rx-eq-bar" style={{ animationDelay: '180ms' }} />
                      <span className="rx-eq-bar" style={{ animationDelay: '360ms' }} />
                    </div>
                  </div>
                )}
              </div>

              <div className="flex-1 min-w-0">
                <div
                  className="text-sm font-semibold truncate"
                  style={{ color: active ? 'var(--rx-accent)' : 'var(--rx-text)' }}
                >
                  {track.title}
                </div>
                <div
                  className="text-xs truncate flex items-center gap-1.5"
                  style={{ color: 'var(--rx-muted)' }}
                >
                  <span className="truncate">{track.artist}</span>
                  {track.metadataOnly ? (
                    <span
                      className="text-[10px] px-1.5 py-0.5 rounded shrink-0"
                      style={{
                        background: 'rgba(255, 200, 90, 0.16)',
                        color: '#e6b85a',
                      }}
                    >
                      Metadata only
                    </span>
                  ) : track.source === 'online' || track.source === 'archive' ? (
                    <span
                      className="text-[10px] px-1.5 py-0.5 rounded shrink-0"
                      style={{
                        background: 'rgba(104, 220, 146, 0.14)',
                        color: 'var(--rx-accent)',
                      }}
                    >
                      {track.formatLabel}
                    </span>
                  ) : track.source === 'server' ? (
                    <span
                      className="text-[10px] px-1.5 py-0.5 rounded shrink-0"
                      style={{
                        background: 'rgba(90, 175, 255, 0.16)',
                        color: '#6bb8ff',
                      }}
                    >
                      {track.formatLabel}
                    </span>
                  ) : track.source === 'local' ? (
                    <span
                      className="text-[10px] px-1.5 py-0.5 rounded shrink-0"
                      style={{
                        background: 'rgba(147, 219, 167, 0.16)',
                        color: 'var(--rx-accent-soft)',
                      }}
                    >
                      {track.formatLabel || 'Local'}
                    </span>
                  ) : null}
                </div>
                {cpPct > 0 && (
                  <div
                    className="mt-1 h-[2px] w-28 rounded-full overflow-hidden"
                    style={{ background: 'var(--rx-track-bg)' }}
                    title={`Resume from ${formatTime(cp!.positionSec)}`}
                  >
                    <div
                      className="h-full"
                      style={{ width: `${cpPct}%`, background: 'var(--rx-accent)' }}
                    />
                  </div>
                )}
              </div>

              <div
                className="w-40 text-xs truncate hidden lg:block"
                style={{ color: 'var(--rx-muted)' }}
              >
                {track.album}
              </div>

              <div
                className="flex items-center gap-0.5 shrink-0"
                onClick={(e) => e.stopPropagation()}
              >
                <button
                  onClick={() => onToggleLike(track)}
                  title={liked ? 'Remove from Liked Songs' : 'Like song'}
                  aria-label={liked ? 'Remove from Liked Songs' : 'Like song'}
                  className="p-1.5 rounded-lg hover:bg-white/10 cursor-pointer transition-colors"
                  style={{ color: liked ? 'var(--rx-accent)' : 'var(--rx-muted)' }}
                >
                  <Heart size={15} fill={liked ? 'currentColor' : 'none'} />
                </button>
                {!track.metadataOnly && (
                  <button
                    onClick={() => onAddToQueue(track)}
                    title="Add to queue"
                    aria-label="Add to queue"
                    className="p-1.5 rounded-lg hover:bg-white/10 cursor-pointer transition-colors hidden sm:inline-flex"
                    style={{ color: 'var(--rx-muted)' }}
                  >
                    <ListPlus size={15} />
                  </button>
                )}
                <button
                  onClick={() => onAddToPlaylist(track)}
                  title="Add to playlist"
                  aria-label="Add to playlist"
                  className="p-1.5 rounded-lg hover:bg-white/10 cursor-pointer transition-colors hidden sm:inline-flex"
                  style={{ color: 'var(--rx-muted)' }}
                >
                  <Plus size={15} />
                </button>
                {onMoveItem && (
                  <>
                    <button
                      onClick={() => onMoveItem(index, -1)}
                      disabled={index === 0}
                      title="Move up"
                      aria-label="Move up"
                      className="p-1 rounded-lg hover:bg-white/10 cursor-pointer disabled:opacity-30 hidden sm:inline-flex"
                      style={{ color: 'var(--rx-muted)' }}
                    >
                      <ArrowUp size={14} />
                    </button>
                    <button
                      onClick={() => onMoveItem(index, 1)}
                      disabled={index === tracks.length - 1}
                      title="Move down"
                      aria-label="Move down"
                      className="p-1 rounded-lg hover:bg-white/10 cursor-pointer disabled:opacity-30 hidden sm:inline-flex"
                      style={{ color: 'var(--rx-muted)' }}
                    >
                      <ArrowDown size={14} />
                    </button>
                  </>
                )}
                {onRemoveFromList && (
                  <button
                    onClick={() => onRemoveFromList(index)}
                    title="Remove from playlist"
                    aria-label="Remove from playlist"
                    className="p-1.5 rounded-lg hover:bg-red-500/15 cursor-pointer transition-colors"
                    style={{ color: 'var(--rx-muted)' }}
                  >
                    <Trash2 size={14} />
                  </button>
                )}
                {onOpenMenu && (
                  <button
                    onClick={() => onOpenMenu(track)}
                    title="More options"
                    aria-label="More options"
                    className="p-1.5 rounded-lg hover:bg-white/10 cursor-pointer transition-colors"
                    style={{ color: 'var(--rx-muted)' }}
                  >
                    <MoreHorizontal size={16} />
                  </button>
                )}
              </div>

              <div
                className="w-11 text-xs text-right tabular-nums hidden sm:block shrink-0"
                style={{ color: 'var(--rx-muted)' }}
              >
                {track.duration > 0 ? formatTime(track.duration) : '—'}
              </div>
            </div>
          );
        })}
      </div>
    </div>
  );
}
