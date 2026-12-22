import type { Track } from '../types';

const DB_NAME = 'revolvix_web_db';
const DB_VERSION = 1;
const STORE_TRACKS = 'local_tracks';

interface StoredLocalTrack {
  id: string;
  title: string;
  artist: string;
  album: string;
  genre: string;
  cover: string;
  duration: number;
  formatLabel: string;
  sha256?: string;
  mimeType?: string;
  fileSize?: number;
  importedAt: number;
  blob: Blob;
}

function openDb(): Promise<IDBDatabase> {
  return new Promise((resolve, reject) => {
    const req = indexedDB.open(DB_NAME, DB_VERSION);
    req.onupgradeneeded = () => {
      const db = req.result;
      if (!db.objectStoreNames.contains(STORE_TRACKS)) {
        db.createObjectStore(STORE_TRACKS, { keyPath: 'id' });
      }
    };
    req.onsuccess = () => resolve(req.result);
    req.onerror = () => reject(req.error);
  });
}

export async function computeSha256Hex(file: Blob): Promise<string | undefined> {
  try {
    if (!crypto?.subtle?.digest) return undefined;
    const buf = await file.arrayBuffer();
    const hash = await crypto.subtle.digest('SHA-256', buf);
    return Array.from(new Uint8Array(hash))
      .map((b) => b.toString(16).padStart(2, '0'))
      .join('');
  } catch {
    return undefined;
  }
}

export async function saveLocalTrackBlob(track: Track, blob: Blob): Promise<void> {
  try {
    const db = await openDb();
    const entry: StoredLocalTrack = {
      id: track.id,
      title: track.title,
      artist: track.artist,
      album: track.album,
      genre: track.genre,
      cover: track.cover,
      duration: track.duration,
      formatLabel: track.formatLabel,
      sha256: track.sha256,
      mimeType: track.mimeType || blob.type,
      fileSize: track.fileSize ?? blob.size,
      importedAt: track.importedAt ?? Date.now(),
      blob,
    };
    await new Promise<void>((resolve, reject) => {
      const tx = db.transaction(STORE_TRACKS, 'readwrite');
      tx.objectStore(STORE_TRACKS).put(entry);
      tx.oncomplete = () => resolve();
      tx.onerror = () => reject(tx.error);
    });
    db.close();
  } catch {
    // IndexedDB may be disabled in private mode; track stays in-session.
  }
}

export async function loadAllLocalTracks(): Promise<Array<{ track: Track; objectUrl: string }>> {
  try {
    const db = await openDb();
    const rows = await new Promise<StoredLocalTrack[]>((resolve, reject) => {
      const tx = db.transaction(STORE_TRACKS, 'readonly');
      const req = tx.objectStore(STORE_TRACKS).getAll();
      req.onsuccess = () => resolve((req.result as StoredLocalTrack[]) ?? []);
      req.onerror = () => reject(req.error);
    });
    db.close();
    return rows
      .sort((a, b) => (b.importedAt ?? 0) - (a.importedAt ?? 0))
      .map((row) => {
        const objectUrl = URL.createObjectURL(row.blob);
        return {
          objectUrl,
          track: {
            id: row.id,
            title: row.title,
            artist: row.artist,
            album: row.album,
            genre: row.genre,
            cover: row.cover,
            duration: row.duration,
            audioUrl: objectUrl,
            source: 'local' as const,
            formatLabel: row.formatLabel,
            downloadable: true,
            sha256: row.sha256,
            mimeType: row.mimeType,
            fileSize: row.fileSize,
            importedAt: row.importedAt,
          },
        };
      });
  } catch {
    return [];
  }
}

export async function updateLocalTrackMetadata(
  id: string,
  patch: Partial<Pick<Track, 'title' | 'artist' | 'album' | 'genre' | 'duration'>>
): Promise<void> {
  try {
    const db = await openDb();
    await new Promise<void>((resolve, reject) => {
      const tx = db.transaction(STORE_TRACKS, 'readwrite');
      const store = tx.objectStore(STORE_TRACKS);
      const getReq = store.get(id);
      getReq.onsuccess = () => {
        const row = getReq.result as StoredLocalTrack | undefined;
        if (!row) return resolve();
        store.put({ ...row, ...patch });
      };
      tx.oncomplete = () => resolve();
      tx.onerror = () => reject(tx.error);
    });
    db.close();
  } catch {
    // Ignore when unavailable.
  }
}

export async function deleteLocalTrackBlob(id: string): Promise<void> {
  try {
    const db = await openDb();
    await new Promise<void>((resolve, reject) => {
      const tx = db.transaction(STORE_TRACKS, 'readwrite');
      tx.objectStore(STORE_TRACKS).delete(id);
      tx.oncomplete = () => resolve();
      tx.onerror = () => reject(tx.error);
    });
    db.close();
  } catch {
    // Ignore when unavailable.
  }
}
