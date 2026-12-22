import { useEffect, useRef, useState } from 'react';
import type { OpenSubsonicConfig, SearchScope, Track } from '../types';
import { searchAudiusTracks, searchInternetArchive, searchJioSaavn, searchMusicBrainz } from './online';
import { searchOpenSubsonic } from './opensubsonic';
import { distinctRecordings } from './search';

type Provider = Exclude<SearchScope, 'all' | 'library' | 'playlists'>;
type Results = Partial<Record<Provider, Track[]>>;
const order: Provider[] = ['jiosaavn', 'audius', 'archive', 'server', 'musicbrainz'];

export function useCatalogSearch(query: string, scope: SearchScope, server: OpenSubsonicConfig | null) {
  const q = query.trim().replace(/\s+/g, ' ');
  const key = scope + ':' + q.toLowerCase();
  const enabled = q.length >= 2 && scope !== 'library' && scope !== 'playlists';
  const cache = useRef(new Map<string, { until: number; tracks: Track[] }>());
  const [state, setState] = useState<{
    key: string; server: typeof server; results: Results; pending: number; failed?: boolean;
  }>();

  useEffect(() => {
    if (!enabled) {
      setState(undefined);
      return;
    }
    const controller = new AbortController();
    const { signal } = controller;
    const timers: number[] = [];
    const providers = order.filter(p => (scope === 'all' ? p !== 'musicbrainz' : scope === p)
      && (p !== 'server' || server));
    const initial: Results = {};
    for (const p of providers) {
      const cacheKey = p + ':' + q.toLowerCase();
      const saved = cache.current.get(cacheKey);
      if (saved && saved.until > Date.now()) {
        initial[p] = saved.tracks;
        continue;
      }
      // Give the primary catalog a head start while the user is typing.
      const delay = scope === 'all' && p !== 'jiosaavn' ? 550 : 220;
      timers.push(window.setTimeout(async () => {
        let tracks: Track[] = [];
        let failed = false;
        try {
          const timeout = AbortSignal.any([signal, AbortSignal.timeout(10000)]);
          switch (p) {
            case 'jiosaavn': tracks = distinctRecordings(await searchJioSaavn(q, timeout)); break;
            case 'audius': tracks = await searchAudiusTracks(q, 12, timeout); break;
            case 'archive': tracks = await searchInternetArchive(q, 8, timeout); break;
            case 'musicbrainz': tracks = await searchMusicBrainz(q, 14, timeout); break;
            case 'server': if (server) tracks = await searchOpenSubsonic(server, q, 16, timeout); break;
          }
        } catch {
          failed = true;
        }
        if (signal.aborted) return;
        if (p !== 'server' && tracks.length) {
          const entries = cache.current;
          entries.set(cacheKey, { until: Date.now() + 120000, tracks });
          if (entries.size > 48) entries.delete(entries.keys().next().value!);
        }
        setState(prev => prev?.key === key && prev.server === server ? {
          ...prev, pending: prev.pending - 1, results: { ...prev.results, [p]: tracks },
          failed: prev.failed || (p === 'jiosaavn' && failed),
        } : prev);
      }, delay));
    }
    setState({ key, server, results: initial, pending: timers.length });
    return () => {
      timers.forEach(t => window.clearTimeout(t));
      controller.abort();
    };
  }, [enabled, key, q, scope, server]);

  const active = enabled && state?.key === key && state.server === server ? state : undefined;
  return {
    results: order.flatMap(p => active?.results[p] ?? []),
    loading: enabled && (!active || active.pending > 0),
    saavn: active?.results.jiosaavn,
    saavnFailed: active?.failed,
  };
}
