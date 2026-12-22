import { useCallback, useEffect, useRef, useState } from 'react';
import { ArrowLeft, ChevronLeft, ChevronRight, ListPlus, Loader2, Pause, Play, RefreshCw } from 'lucide-react';
import type { SaavnItem, Track } from '../types';
import { decodeCatalogText, decodeTrack } from '../utils/online';
import { BROWSE_CATEGORIES } from '../data/catalog';
import { TrackTable } from './TrackTable';

type Shelf = { title: string; items: SaavnItem[] };
type Play = (tracks: Track[], index: number) => void;
let lastHome: { shelves: Shelf[]; time: number } | undefined;

async function getRows<T>(path: string, signal: AbortSignal): Promise<T[]> {
  const response = await fetch('/api/music/' + path, { signal });
  if (!response.ok) throw new Error('JioSaavn unavailable');
  const rows = await response.json();
  if (!Array.isArray(rows)) throw new Error('Unexpected data');
  return rows;
}

function useFeed<T>(load: (signal: AbortSignal) => Promise<T[]>, initial?: T[]) {
  const [rows, setRows] = useState(initial);
  const [loading, setLoading] = useState(!initial);
  const [failed, setFailed] = useState(false);
  const [attempt, setAttempt] = useState(0);
  useEffect(() => {
    if (!attempt && initial) return;
    const controller = new AbortController();
    setFailed(false);
    setLoading(true);
    load(controller.signal).then(data => {
      if (!controller.signal.aborted) setRows(data);
    }).catch(() => {
      if (!controller.signal.aborted) setFailed(true);
    }).finally(() => {
      if (!controller.signal.aborted) setLoading(false);
    });
    return () => controller.abort();
  }, [attempt, load, initial]);
  return { rows, failed, loading, retry: () => setAttempt(n => n + 1) };
}

async function loadHome(signal: AbortSignal) {
  const rows = await getRows<Shelf>('home', signal);
  if (!rows.length) throw new Error('Empty feed');
  const shelves = rows.map(shelf => ({
    title: shelf.title,
    items: shelf.items.map(item => ({
      ...item, title: decodeCatalogText(item.title), subtitle: decodeCatalogText(item.subtitle),
      track: item.track && decodeTrack(item.track),
    })),
  }));
  if (!signal.aborted) lastHome = { shelves, time: Date.now() };
  return shelves;
}

const collections = new Map<string, { time: number; items: SaavnItem[] }>();

// A key per query keeps stale cards out of the next search while typing.
export function CollectionSearch({ query, kind, expanded, open }: {
  query: string; kind: 'playlist' | 'album'; expanded: boolean; open: (item: SaavnItem) => void;
}) {
  const term = query.trim().toLowerCase();
  const genre = kind === 'playlist' && BROWSE_CATEGORIES.some(cat => cat.name.toLowerCase() === term);
  const key = kind + 's?q=' + encodeURIComponent(term) + (genre ? '&genre=1' : '');
  const [initial] = useState(() => {
    const hit = collections.get(key);
    return hit && Date.now() - hit.time < 120000 ? hit.items : undefined;
  });
  const load = useCallback(async (signal: AbortSignal) => {
    await new Promise<void>((resolve, reject) => {
      const timer = window.setTimeout(resolve, 300);
      signal.addEventListener('abort', () => { clearTimeout(timer); reject(signal.reason); }, { once: true });
    });
    const rows = await getRows<SaavnItem>(key, signal);
    const items = rows.map(row => ({ ...row, title: decodeCatalogText(row.title), subtitle: decodeCatalogText(row.subtitle) }));
    if (!signal.aborted) {
      collections.set(key, { items, time: Date.now() });
      if (collections.size > 48) collections.delete(collections.keys().next().value!);
    }
    return items;
  }, [key]);
  const { rows, loading, failed, retry } = useFeed(load, initial);
  const label = kind === 'playlist' ? 'playlists' : 'albums';
  const title = 'JioSaavn ' + label;
  if (loading) return <p role="status" className="text-sm text-[var(--rx-muted)]">Finding {title}…</p>;
  if (failed) return <p role="status" className="text-sm">Couldn’t load {title}. <button className="underline cursor-pointer" onClick={retry}>Retry</button></p>;
  if (!rows?.length) return expanded ? <p role="status">No {title} found for “{query}”.</p> : null;
  return <ShelfRow shelf={{ title, items: rows }} open={open} expanded={expanded}
    heading={genre && expanded ? query + ' playlists on JioSaavn' : title} />;
}

const round = 'rounded-full p-2 cursor-pointer bg-[var(--rx-card)] hover:bg-[var(--rx-card-hover)]';

function ShelfRow({ shelf, open, expanded = false, heading }: { shelf: Shelf; heading?: string; open: (item: SaavnItem) => void; expanded?: boolean }) {
  const strip = useRef<HTMLDivElement>(null);
  function scroll(direction: number) {
    const el = strip.current;
    if (el) el.scrollBy({ left: direction * el.clientWidth, behavior: 'smooth' });
  }
  return (
    <section aria-label={shelf.title}>
      <div className="flex items-center justify-between mb-4">
        <h2 className="text-xl sm:text-2xl font-bold tracking-tight">{heading ?? shelf.title}</h2>
        {!expanded && <div className="flex gap-2">
          <button className={round} aria-label={'Previous in ' + shelf.title} onClick={() => scroll(-1)}><ChevronLeft size={16}/></button>
          <button className={round} aria-label={'Next in ' + shelf.title} onClick={() => scroll(1)}><ChevronRight size={16}/></button>
        </div>}
      </div>
      <div ref={strip} className={expanded ? "grid grid-cols-2 sm:grid-cols-3 lg:grid-cols-4 xl:grid-cols-6 gap-4" : "flex gap-4 overflow-x-auto snap-x snap-mandatory pb-2 [scrollbar-width:none]"}>
        {shelf.items.map(item => (
          <button key={item.kind + item.id} onClick={() => open(item)}
            className={'group snap-start shrink-0 min-w-0 text-left cursor-pointer self-start ' + (expanded ? '' : 'w-[42%] sm:w-[29%] lg:w-[21%] xl:w-[16%]')}
            title={item.title}>
            <div className="relative rounded-2xl overflow-hidden aspect-square bg-[var(--rx-card)] mb-2.5">
              <img src={item.cover} loading="lazy" alt="" className="w-full h-full object-cover transition-transform group-hover:scale-105"/>
              <span className="absolute right-2 bottom-2 rounded-full p-3 bg-[var(--rx-accent)] text-[var(--rx-accent-ink)] opacity-0 group-hover:opacity-100 group-focus-visible:opacity-100">
                {item.track ? <Play size={18} fill="currentColor"/> : <ChevronRight size={18}/>}
              </span>
            </div>
            <span className="block truncate font-bold text-sm">{item.title}</span>
            <span className="block text-xs mt-1 truncate text-[var(--rx-muted)] capitalize">
              {item.kind}{item.subtitle && ' · ' + item.subtitle}
            </span>
          </button>
        ))}
      </div>
    </section>
  );
}

export function SaavnHome({ onPlay, onOpen }: { onPlay: Play; onOpen: (item: SaavnItem) => void }) {
  const [initial] = useState(() => lastHome && Date.now() - lastHome.time < 300000 ? lastHome.shelves : undefined);
  const { rows, loading, failed, retry } = useFeed(loadHome, initial);
  return (
    <div className="space-y-6">
      <div className="flex items-center gap-3 text-sm text-[var(--rx-muted)]">
        <span role="status">{loading ? 'Loading JioSaavn…' : failed ? 'Couldn’t refresh JioSaavn.' : 'From JioSaavn'}</span>
        <button className={round} aria-label="Refresh JioSaavn" onClick={retry} disabled={loading}>
          {loading ? <Loader2 size={15} className="animate-spin"/> : <RefreshCw size={15}/>}
        </button>
      </div>
      {rows?.map(shelf => <ShelfRow key={shelf.title} shelf={shelf} open={item => {
        if (!item.track) return onOpen(item);
        const songs = shelf.items.flatMap(entry => entry.track ? [entry.track] : []);
        onPlay(songs, songs.indexOf(item.track));
      }} />)}
    </div>
  );
}

type CollectionProps = Omit<React.ComponentProps<typeof TrackTable>, 'tracks' | 'onPlayTrack'> & {
  item: SaavnItem; onPlay: Play; onBack: () => void;
  active: boolean; onTogglePlayback: () => void; onQueueAll: (songs: Track[]) => void;
};

export function SaavnCollection({ item, onPlay, onBack, active, onTogglePlayback, onQueueAll, ...table }: CollectionProps) {
  const [load] = useState(() => async (signal: AbortSignal) =>
    (await getRows<Track>(item.kind + '/' + item.id, signal)).map(decodeTrack));
  const { rows, failed, loading, retry } = useFeed(load);
  const fromCollection = active && rows?.some(t => t.id === table.currentTrackId);
  const playing = fromCollection && table.isPlaying;
  const [coverFailed, setCoverFailed] = useState(false);
  const cover = coverFailed || item.cover.startsWith('/') ? rows?.[0]?.cover ?? item.cover : item.cover;
  return (
    <section className="px-4 sm:px-8 py-6 space-y-6 max-w-[1400px]">
      <button onClick={onBack} className="flex items-center gap-2 cursor-pointer text-sm hover:underline"><ArrowLeft size={16}/>Back</button>
      <div className="flex items-center gap-5">
        <img src={cover} onError={() => setCoverFailed(true)} alt="" className="w-24 sm:w-44 aspect-square object-cover rounded-2xl"/>
        <div className="min-w-0">
          <p className="text-xs uppercase tracking-wide text-[var(--rx-muted)]">JioSaavn · {item.kind}</p>
          <h1 className="font-bold text-xl sm:text-3xl my-2">{item.title}</h1>
          {rows && rows.length > 0 && <div className="flex flex-wrap items-center gap-2"><button className="flex items-center gap-2 rounded-full px-4 py-2 font-semibold text-sm bg-[var(--rx-accent)] text-[var(--rx-accent-ink)] cursor-pointer"
            onClick={() => playing ? onTogglePlayback() : onPlay(rows, 0)}>
              {playing ? <><Pause size={15} fill="currentColor"/> Pause</> : <><Play size={15} fill="currentColor"/> Play all ({rows.length})</>}
            </button>
            <button className="inline-flex items-center gap-1.5 text-sm cursor-pointer rounded-full px-3 py-2 bg-[var(--rx-card)]" onClick={() => onQueueAll(rows)}>
              <ListPlus size={16}/> Add to queue
            </button>
          </div>}
        </div>
      </div>
      {loading ? <p role="status">Loading songs…</p> : failed || !rows?.length ?
        <p role="status">{failed ? 'Couldn’t load JioSaavn.' : 'No songs available.'} <button className="underline cursor-pointer" onClick={retry}>Retry</button></p> :
        <TrackTable {...table} tracks={rows} onPlayTrack={(song, index) => active && song.id === table.currentTrackId ? onTogglePlayback() : onPlay(rows, index)}/>}
    </section>
  );
}
