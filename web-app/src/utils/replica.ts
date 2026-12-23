import type { Listen, Track, Playlist, PlaybackCheckpoint } from '../types';
import type { SyncChangeRow } from './cloudSync';

type Kind = SyncChangeRow['kind'];
type Data = Record<string, unknown>;
type Edit = { kind: Kind; id: string; base: number; data: Data; sent: boolean };
type State = { cursor: number; rows: Record<string, SyncChangeRow>; edits: Edit[]; seeded?: boolean };
export type Descriptor = { track_key: string; title: string; artist: string; album: string; duration_ms: number; cover?: string };
export type Collection = { name?: string; description?: string; tracks: Descriptor[]; index?: number; position_ms?: number };
const entity = (kind: Kind, data: Data) => kind === 'resume' ? 'resume' :
  kind === 'favorite' ? 'favorite:' + data.track_key : 'document:' + data.key;
const keyOf = (row: Edit | SyncChangeRow) => entity(row.kind, row.data);
export const cloudKey = (t: Track) => t.sha256 || (t.id.startsWith('archive:') ? 'internetArchive:' + t.id.slice(8) : t.id);
const valid = /^(?:[0-9a-f]{64}|(?:jiosaavn|audius|internetArchive|youtube|itunes|opensubsonic):[\w.-]{1,320})$/;
export function describe(t: Track): Descriptor | undefined {
  const track_key = cloudKey(t);
  if (!valid.test(track_key)) return;
  const clip = (s: string) => Array.from(s || '').slice(0, 512).join('');
  return { track_key, title: clip(t.title.trim()) || 'Untitled', artist: clip(t.artist), album: clip(t.album),
    duration_ms: Math.max(0, Math.min(2147483647, Math.round(t.duration * 1000) || 0)),
    ...(/^https:\/\/[\w.-]+\.saavncdn\.com\/[^?#]+$/.test(t.cover) ? { cover: t.cover } : {}) };
}

export function resolveTrack(d: Descriptor, byKey: Map<string, Track>): Track | undefined {
  const key = d.track_key;
  if (byKey.has(key)) return byKey.get(key);
  const [source, id] = key.split(':');
  if (!id || !valid.test(key)) return;
  const common = { id:key, title:d.title, artist:d.artist || '', album:d.album || '', genre:'',
    duration:(d.duration_ms || 0)/1000, cover:d.cover || '/revolvix-planet.png' };
  if (source === 'jiosaavn' && /^[\w-]{1,64}$/.test(id))
    return {...common, source:'online', formatLabel:'JioSaavn', audioUrl:'/api/music/stream/' + id};
  if (source === 'audius') return {...common, source:'online', formatLabel:'Audius',
    audioUrl:'https://api.audius.co/v1/tracks/' + id + '/stream?app_name=REVOLVIX'};
  if (source === 'internetArchive') return {...common, id:'archive:'+id, source:'archive', formatLabel:'Internet Archive',
    audioUrl:'', archiveIdentifier:id};
}

// Persist changes before sending. A lost response retries exactly the same
// mutation ID, while a newer edit keeps its own place in the outbox.
export class AccountReplica {
  state: State;
  storageKey: string;
  wake = () => {};
  constructor(storageKey: string) {
    this.storageKey = storageKey;
    this.state = JSON.parse(localStorage.getItem(storageKey) || 'null') || {cursor:0, rows:{}, edits:[]};
  }
  persist() { localStorage.setItem(this.storageKey, JSON.stringify(this.state)); }
  put(kind: Kind, data: Data) {
    const key = entity(kind,data);
    const edits = this.state.edits;
    const edit = edits.find(e=>!e.sent && keyOf(e) === key &&
      (kind !== 'resume' || e.data.track_key === data.track_key));
    if (edit) edit.data = data;
    else edits.push({kind, data, id:crypto.randomUUID(), base:this.state.rows[key]?.revision ?? 0, sent:false});
    this.persist();
    this.wake();
  }
  doc(key:string, value:unknown) { this.put('document',{key,value}); }
  values() {
    const rows = new Map(Object.entries(this.state.rows).map(([k,v])=>[k,v.data]));
    for (const edit of this.state.edits) rows.set(keyOf(edit),edit.data);
    return rows;
  }
  searches() {
    const result: {key:string; term:string; at:number}[] = [];
    for (const [key,data] of this.values()) {
      if (key.startsWith('document:search:') && data.value) {
        const v = data.value as {term:string;at:number};
        result.push({key:String(data.key), term:v.term,at:v.at});
      }
    }
    return result.sort((a,b)=>b.at-a.at);
  }
  search(term:string, at=Date.now()) {
    const q=term.trim().replace(/\s+/g,' ');
    if (!q || q.length>250) return;
    const existing=this.searches().find(row=>row.term.toLowerCase()===q.toLowerCase());
    this.doc(existing?.key ?? 'search:'+crypto.randomUUID(), {term:q,at});
  }
  forgetSearch(term?:string) {
    for(const row of this.searches()) if (!term || row.term.toLowerCase()===term.toLowerCase()) this.doc(row.key,null);
  }
  listen(t:Track, entry:Listen) {
    const d=describe(t);
    if (!d) return;
    entry.eventKey='listen:'+crypto.randomUUID();
    this.doc(entry.eventKey,{...d,at:entry.playedAt});
  }
  forgetListen(entry: Listen, track?:Track) {
    const key=track ? cloudKey(track) : entry.trackId;
    if (valid.test(key)) this.doc(entry.eventKey ?? 'listen:'+crypto.randomUUID(),
      {track_key:key, title:'Removed', removed:true,at:entry.playedAt});
  }
  resume(track:Track, position:number) {
    const d=describe(track);
    if (!d) return;
    const {cover,...meta}=d;
    this.put('resume',{...meta,position_ms:Math.min(2147483647,Math.max(0,Math.round(position*1000)))});
  }
  async sync(pull:(cursor:number)=>Promise<{changes:SyncChangeRow[];cursor:number;hasMore:boolean}>,
    apply:(edit:Edit)=>Promise<{status:'applied'|'conflict';revision?:number}>) {
    const state=this.state;
    let conflict=false;
    const read=async()=>{
      for (;;) {
        const page=await pull(state.cursor);
        if (page.cursor < state.cursor || (page.hasMore && page.cursor===state.cursor)) throw Error('Invalid sync cursor');
        for(const row of page.changes) {
          const k=keyOf(row);
          if (row.kind==='resume') state.rows['history:'+row.data.track_key]=row;
          if ((state.rows[k]?.revision ?? 0)<=row.revision) state.rows[k]=row;
        }
        state.cursor=page.cursor;
        this.persist();
        if(!page.hasMore) break;
      }
    };
    await read();
    for(let count=0;state.edits.length && count<40;count++) {
      const edit=state.edits[0];
      const key=keyOf(edit);
      if(!edit.sent) {
        // A new action can supersede the previous resume, but an offline
        // document must never silently overwrite a concurrent edit.
        if(edit.kind==='resume') edit.base=state.rows[key]?.revision ?? 0;
        edit.sent=true;
        this.persist();
      }
      const result=await apply(edit);
      if(result.status==='applied' && result.revision) {
        for(const pending of state.edits) if(!pending.sent && keyOf(pending)===key) pending.base=result.revision;
      } else if(result.status==='conflict') conflict=true;
      else throw Error('Unexpected sync response');
      state.edits.shift();
      this.persist();
    }
    await read();
    return conflict;
  }

  project(tracks:Track[]) {
    const lookup=new Map(tracks.map(t=>[cloudKey(t),t]));
    const online=new Map<string,Track>();
    function find(d:Descriptor) {
      const t=resolveTrack(d,lookup);
      if(t && (t.source==='online'||t.source==='archive')) online.set(t.id,t);
      return t;
    }
    const likes=new Map<string,boolean>();
    const playlists=new Map<string,Playlist|null>();
    const prefs=new Map<string,string>();
    const lyrics=new Map<string,string>();
    const checkpoints:Record<string,PlaybackCheckpoint>={};
    const listens:Listen[]=[];
    const events=new Set<string>();
    const fallback=new Map<string,Listen>();
    let queue: Collection|undefined;
    for(const [k,data] of this.values()) {
      const d=data as Descriptor;
      if(k.startsWith('favorite:')) {
        const t=find(d); if(t) likes.set(t.id,Boolean(data.liked));
      } else if(k==='resume'||k.startsWith('history:')) {
        const t=find(d); if(!t) continue;
        const updatedAt=Date.parse(String(data.updated_at))||0;
        if((checkpoints[t.id]?.updatedAt ?? -1)>updatedAt) continue;
        checkpoints[t.id]={trackId:t.id,title:t.title,artist:t.artist,sha256:t.sha256,
          durationSec:t.duration,positionSec:Number(data.position_ms)/1000,updatedAt};
        fallback.set(t.id,{trackId:t.id,playedAt:updatedAt});
      } else if(k.startsWith('document:listen:') && data.value) {
        const event=data.value as Descriptor & {at:number; removed?:boolean};
        const id=lookup.get(event.track_key)?.id ?? event.track_key;
        events.add(id);
        if(event.removed) continue;
        const t=find(event);
        listens.push({trackId:t?.id ?? id,eventKey:String(data.key),playedAt:event.at});
      } else if(k.startsWith('document:playlist:')) {
        const id=String(data.key).slice(9);
        const pl=data.value as Collection|null;
        playlists.set(id,pl && {id,name:pl.name || 'Playlist',description:pl.description||'',
          createdAt:Date.parse(String(data.updated_at))||0,trackIds:pl.tracks.map(t=>find(t)?.id ?? t.track_key)});
      } else if(k==='document:queue' && data.value) {
        queue=data.value as Collection;
        queue.tracks.forEach(find);
      } else if(k.startsWith('document:pref:') && typeof data.value==='string') {
        prefs.set(String(data.key).slice(5),data.value);
      } else if(k.startsWith('document:lyrics:') && typeof data.value==='string') {
        const key=String(data.key).slice(7);
        lyrics.set(lookup.get(key)?.id ?? key,data.value);
      }
    }
    for(const [id,item] of fallback) if(!events.has(id)) listens.push(item);
    for(const id of events) if(!listens.some(l=>l.trackId===id)) delete checkpoints[id];
    const queries=new Map<string,string>();
    for(const row of this.searches()) if(!queries.has(row.term.toLowerCase()))queries.set(row.term.toLowerCase(),row.term);
    return {online:[...online.values()],likes,playlists,prefs,queue,lyrics,checkpoints,
      searches:[...queries.values()].slice(0,50),listens:listens.sort((a,b)=>b.playedAt-a.playedAt).slice(0,200)};
  }
}
