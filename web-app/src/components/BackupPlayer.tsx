import { useEffect, useRef, useState } from 'react';
import { ExternalLink, X } from 'lucide-react';

type Video = { id: string; title: string; channel?: string; duration?: string };

export function BackupPlayer({ query, onClose }: { query: string; onClose: () => void }) {
  const dialog = useRef<HTMLDialogElement>(null);
  const [videos, setVideos] = useState<Video[] | null>(null);
  const [choice, setChoice] = useState<Video>();
  const [cloud, setCloud] = useState(false);
  const [url, setUrl] = useState('');
  const [audio, setAudio] = useState('');
  const [widget, setWidget] = useState('');
  const [message, setMessage] = useState('');
  const [busy, setBusy] = useState(false);
  const request = useRef<AbortController>();
  const encoded = encodeURIComponent(query);

  useEffect(() => {
    const el = dialog.current!;
    el.showModal();
    return () => {
      el.close();
      request.current?.abort();
    };
  }, []);

  useEffect(() => {
    const controller = new AbortController();
    fetch('/api/music/youtube?q=' + encoded, { signal: controller.signal })
      .then(r => r.ok ? r.json() : [])
      .then(data => { if (!controller.signal.aborted) setVideos(data); })
      .catch(() => { if (!controller.signal.aborted) setVideos([]); });
    return () => controller.abort();
  }, [encoded]);

  useEffect(() => () => { if (audio) URL.revokeObjectURL(audio); }, [audio]);

  async function loadOriginal() {
    const controller = new AbortController();
    request.current = controller;
    setAudio('');
    setWidget('');
    setBusy(true);
    setMessage('');
    try {
      const res = await fetch('/api/music/soundcloud', {
        method: 'POST', headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ url: url.trim() }), signal: controller.signal,
      });
      if (res.status === 400) return setMessage('Paste a public SoundCloud track link.');
      if (!res.ok || !res.headers.get('Content-Type')?.startsWith('audio/')) {
        const link = url.trim().match(/^https:\/\/(?:www\.)?soundcloud\.com\/[\w-]+\/[\w-]+(?=\/?(?:\?|$))/);
        if (!link) return setMessage('Paste a public SoundCloud track link.');
        setWidget(link[0]);
        return setMessage('No original available through scdl. Try the SoundCloud player.');
      }
      const blob = await res.blob();
      if (!controller.signal.aborted) setAudio(URL.createObjectURL(blob));
    } catch {
      if (!controller.signal.aborted) setMessage('Original unavailable. Try another track or listen on SoundCloud.');
    } finally {
      if (!controller.signal.aborted) setBusy(false);
    }
  }

  const pill = 'rounded-full px-4 py-2 text-sm font-semibold cursor-pointer bg-white/10 hover:bg-white/20 aria-pressed:bg-emerald-300 aria-pressed:text-black';
  return (
    <dialog ref={dialog} aria-labelledby="backup-title" onCancel={onClose}
      className="m-auto rounded-3xl w-[min(94vw,38rem)] max-h-[90dvh] overflow-y-auto p-5 bg-zinc-950 text-white backdrop:bg-black/70"
      onKeyDown={e => e.stopPropagation()}>
      <div className="flex items-center justify-between gap-4">
        <h2 id="backup-title" className="text-lg font-bold truncate">{query}</h2>
        <button aria-label="Close alternatives" className="cursor-pointer p-2" onClick={onClose}><X size={18}/></button>
      </div>
      <div className="flex gap-2 my-4">
        <button className={pill} aria-pressed={!cloud} onClick={() => setCloud(false)}>YouTube</button>
        <button className={pill} aria-pressed={cloud} onClick={() => setCloud(true)}>SoundCloud</button>
      </div>
      {cloud ? (
        <div className="space-y-4 text-sm">
          <a className="inline-flex gap-1 items-center underline" target="_blank" rel="noreferrer"
            href={'https://soundcloud.com/search/sounds?q=' + encoded}>Find a track on SoundCloud <ExternalLink size={14}/></a>
          <p className="text-zinc-300">Paste a track link. Local scdl checks for an artist-enabled original up to 64 MB. Otherwise, try the SoundCloud player.</p>
          <form className="flex flex-wrap gap-2" onSubmit={e => { e.preventDefault(); void loadOriginal(); }}>
            <input type="url" required value={url} onChange={e => setUrl(e.target.value)}
              aria-label="SoundCloud track URL" placeholder="https://soundcloud.com/artist/song"
              className="min-w-0 flex-1 rounded-xl bg-white/10 px-3 py-2"/>
            <button className={pill} disabled={busy}>{busy ? 'Loading…' : 'Load track'}</button>
          </form>
          {message && <p role="status">{message}</p>}
          {audio && <audio controls className="w-full" src={audio} />}
          {widget && <iframe className="w-full rounded-xl" title="SoundCloud player"
            src={'https://w.soundcloud.com/player/?url=' + encodeURIComponent(widget)} />}
        </div>
      ) : (
        <div className="space-y-3 text-sm">
          {choice && <>
            <iframe className="aspect-video w-full rounded-xl" title={choice.title}
              src={'https://www.youtube.com/embed/' + choice.id + '?autoplay=1'}
              allow="autoplay; encrypted-media; picture-in-picture" allowFullScreen />
            <a className="underline" target="_blank" rel="noreferrer" href={'https://www.youtube.com/watch?v=' + choice.id}>Open selected video on YouTube</a>
          </>}
          {!videos ? <p role="status">Searching YouTube…</p> : videos.length === 0 ?
            <p>Couldn’t load matches here. Try the full YouTube search.</p> :
            <div className="max-h-[42dvh] overflow-y-auto">
              <p className="mb-2 text-zinc-400">Select a video to open YouTube. Some videos also play here.</p>
              {videos.map(video => (
                <div key={video.id} className="flex items-center gap-2 py-2 border-b border-white/10">
                  <a target="_blank" rel="noreferrer" href={'https://www.youtube.com/watch?v=' + video.id}
                    onClick={() => setChoice(undefined)}
                    className="flex flex-1 items-center gap-3 text-left rounded-lg hover:underline">
                    <img src={'https://i.ytimg.com/vi/' + video.id + '/mqdefault.jpg'} alt="" className="hidden sm:block w-24 rounded-md" />
                    <span><strong className="line-clamp-2">{video.title}</strong>
                      <span className="text-zinc-400">{[video.channel, video.duration].filter(Boolean).join(' · ')}</span></span>
                    <ExternalLink className="shrink-0" size={14} />
                  </a>
                  <button onClick={() => setChoice(video)} aria-pressed={choice?.id === video.id}
                    aria-label={'Play here – ' + video.title} className={pill}>Play here</button>
                </div>
              ))}
            </div>}
          <a className="inline-flex gap-1 items-center underline" href={'https://www.youtube.com/results?search_query=' + encoded}
            target="_blank" rel="noreferrer">Search on YouTube <ExternalLink size={14}/></a>
        </div>
      )}
    </dialog>
  );
}
