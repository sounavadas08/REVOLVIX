import test from 'node:test';
import assert from 'node:assert/strict';

const store = new Map();
globalThis.localStorage = {
  getItem: (k) => (store.has(k) ? store.get(k) : null),
  setItem: (k, v) => store.set(k, String(v)),
  removeItem: (k) => store.delete(k),
};

const { AccountReplica, describe } = await import('../src/utils/replica.ts');

test('AccountReplica describes online tracks, retries idempotently, and handles conflicts', async () => {
  store.clear();
  const replica = new AccountReplica('revolvix.web.replica:test-user');

  const onlineTrack = {
    id: 'jiosaavn:abc123',
    title: 'Night Drive',
    artist: 'Artist One',
    album: 'Midnight',
    genre: 'Pop',
    cover: 'https://c.saavncdn.com/123/cover-500x500.jpg',
    duration: 215,
    audioUrl: '/api/music/stream/abc123',
    source: 'online',
    formatLabel: 'JioSaavn',
  };

  const d = describe(onlineTrack);
  assert.equal(d.track_key, 'jiosaavn:abc123');
  assert.equal(d.cover, 'https://c.saavncdn.com/123/cover-500x500.jpg');
  assert.equal(d.duration_ms, 215000);
  assert.equal('audioUrl' in d, false);

  replica.put('favorite', { ...d, liked: true });
  replica.search('Night Drive', 1000);
  replica.doc('playlist:pl-1', { name: 'Mix', description: 'Test', tracks: [d] });
  replica.doc('pref:theme', 'dark');
  replica.doc('lyrics:jiosaavn:abc123', '[00:01.00] Hello world');

  const projBefore = replica.project([]);
  assert.equal(projBefore.likes.get('jiosaavn:abc123'), true);
  assert.deepEqual(projBefore.searches, ['Night Drive']);
  assert.equal(projBefore.playlists.get('pl-1').name, 'Mix');
  assert.equal(projBefore.prefs.get('theme'), 'dark');
  assert.equal(projBefore.lyrics.get('jiosaavn:abc123'), '[00:01.00] Hello world');

  const sentIds = [];
  let failOnce = true;
  await assert.rejects(() =>
    replica.sync(
      async (cursor) => ({ cursor, hasMore: false, changes: [] }),
      async (edit) => {
        sentIds.push(edit.id);
        if (failOnce) {
          failOnce = false;
          throw new Error('network drop');
        }
        return { status: 'applied', revision: sentIds.length };
      }
    )
  );

  const firstId = sentIds[0];
  let rev = 10;
  const conflict = await replica.sync(
    async (cursor) => ({
      cursor: cursor === 0 ? 5 : cursor,
      hasMore: false,
      changes: cursor === 0 ? [{
        kind: 'favorite',
        revision: 5,
        data: {
          track_key: 'audius:xyz9',
          title: 'Cloud Song',
          artist: 'Indie',
          album: '',
          duration_ms: 180000,
          liked: true,
        },
      }] : [],
    }),
    async (edit) => {
      sentIds.push(edit.id);
      if (edit.id === firstId) {
        assert.equal(edit.sent, true);
        return { status: 'conflict' };
      }
      return { status: 'applied', revision: ++rev };
    }
  );

  assert.equal(conflict, true);
  assert.equal(replica.state.edits.length, 0);
  const projAfter = replica.project([]);
  assert.equal(projAfter.likes.get('audius:xyz9'), true);
});
