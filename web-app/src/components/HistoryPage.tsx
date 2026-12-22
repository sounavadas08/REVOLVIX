import { Clock, ListPlus, Play, Search, X } from 'lucide-react';
import type { Listen, Track } from '../types';

type Tab = 'listening' | 'searches';
type Props = {
  tab: Tab;
  trackMap: Map<string, Track>;
  listens: Listen[];
  searches: string[];
  onTab: (tab: Tab) => void;
  onSearch: (query: string) => void;
  onPlay: (songs: Track[], index: number) => void;
  onQueue: (track: Track) => void;
  onRemoveListen: (index: number) => void;
  onRemoveSearch: (query: string) => void;
  onClear: () => void;
};

const date = new Intl.DateTimeFormat(undefined, { dateStyle: 'medium', timeStyle: 'short' });
const action = 'rounded-full p-2.5 cursor-pointer text-[var(--rx-muted)] hover:bg-[var(--rx-card-hover)] hover:text-[var(--rx-text)]';

export function HistoryPage({ tab, trackMap, listens, searches, onTab, onSearch, onPlay, onQueue,
  onRemoveListen, onRemoveSearch, onClear }: Props) {
  const listening = tab === 'listening';
  const rows = listens.flatMap(({ trackId, playedAt }, index) => {
    const track = trackMap.get(trackId);
    return track ? [{ track, playedAt, index }] : [];
  });
  const songs = rows.map(row => row.track);
  const count = listening ? listens.length : searches.length;
  return (
    <div className="rx-view-enter px-4 sm:px-8 py-6 max-w-[1200px] space-y-6">
      <h1 className="text-2xl sm:text-3xl font-extrabold tracking-tight">History</h1>
      <div className="flex flex-wrap gap-2 items-center">
        {(['listening', 'searches'] as const).map(key => (
          <button key={key} aria-pressed={tab === key} onClick={() => onTab(key)}
            className={'cursor-pointer rounded-full text-sm font-semibold px-4 py-2 ' + (tab === key
              ? 'bg-[var(--rx-accent)] text-[var(--rx-accent-ink)]' : 'bg-[var(--rx-card)]')}>
            {key === 'listening' ? 'Listening history' : 'Search history'}
          </button>
        ))}
        {count > 0 && <button className="ml-auto text-sm cursor-pointer hover:underline text-[var(--rx-muted)]"
          onClick={onClear}>Clear all</button>}
      </div>
      {!count ? (
        <div className="py-14 text-center text-sm text-[var(--rx-muted)]">
          <Clock size={32} className="mx-auto mb-4"/>
          {listening ? 'Songs you play will appear here.' : 'Your recent searches will appear here.'}
        </div>
      ) : listening ? (
        <ol aria-label="Recent plays">
          {rows.map(({ track, playedAt, index }, i) => (
            <li key={index} className="flex items-center gap-1 rounded-xl hover:bg-[var(--rx-card)] px-2">
              <button onClick={() => onPlay(songs, i)} aria-label={'Play ' + track.title}
                className="group flex gap-3 items-center min-w-0 flex-1 text-left cursor-pointer py-2">
                <span className="relative shrink-0">
                  <img src={track.cover} loading="lazy" alt="" className="w-12 h-12 rounded-lg object-cover"/>
                  <span className="absolute inset-0 hidden group-hover:grid place-items-center bg-black/50 text-white rounded-lg">
                    <Play size={18} fill="currentColor"/>
                  </span>
                </span>
                <span className="min-w-0 flex-1 sm:flex items-center gap-3">
                  <span className="block min-w-0 flex-1">
                    <span className="block truncate font-semibold text-sm">{track.title}</span>
                    <span className="block truncate text-xs text-[var(--rx-muted)]">{track.artist}</span>
                  </span>
                  {playedAt > 0 && <time className="block text-xs text-[var(--rx-muted)]">{date.format(playedAt)}</time>}
                </span>
              </button>
              <button className={action} aria-label={'Queue ' + track.title} onClick={() => onQueue(track)}><ListPlus size={18}/></button>
              <button className={action} aria-label={'Remove ' + track.title} onClick={() => onRemoveListen(index)}><X size={16}/></button>
            </li>
          ))}
          {rows.length < listens.length && <li className="text-sm text-[var(--rx-muted)] py-4">Some songs are unavailable in this library.</li>}
        </ol>
      ) : (
        <ol aria-label="Recent searches">
          {searches.map(term => (
            <li key={term} className="flex items-center rounded-xl hover:bg-[var(--rx-card)] px-2">
              <button onClick={() => onSearch(term)} className="flex items-center gap-3 flex-1 min-w-0 cursor-pointer py-3 text-left">
                <Search size={17} className="shrink-0 text-[var(--rx-muted)]"/>
                <span className="truncate text-sm font-semibold">{term}</span>
              </button>
              <button className={action} aria-label={'Remove ' + term} onClick={() => onRemoveSearch(term)}><X size={16}/></button>
            </li>
          ))}
        </ol>
      )}
    </div>
  );
}
