import test from 'node:test';
import assert from 'node:assert/strict';
import { realIds, realEntries, realPlaylists, realTracks } from '../src/utils/libraryCleanup.ts';
import { distinctRecordings, indexLibrary, localMatches, predict } from '../src/utils/search.ts';

import { prepareQueue, recentTracks, rememberSearch, moveUpcoming, shuffleUpcoming, restoreUpcoming } from '../src/utils/playback.ts';

const song = { id: 'jiosaavn:1', title: 'Tum Hi Ho', artist: 'Mithoon, Arijit Singh',
  album: 'Aashiqui 2', genre: 'Hindi', duration: 262 };

test('search excludes saved iTunes previews without changing the library', () => {
  const tracks = [song, { ...song, id: 'itunes:1' }];
  assert.deepEqual(localMatches(indexLibrary(tracks), 'Tum Hi'), [song]);
  assert.equal(tracks.length, 2);
});

test('migration removes demo references and preserves personal library data', () => {
  const ids = ['rx-01', 'rx-12', 'local-123', song.id];
  const personal = { id: 'my-mix', name: 'My playlist', trackIds: ids };
  const cleaned = realPlaylists([personal, { id: 'pl-focus-flow', trackIds: ['rx-05'] },
    { id: 'pl-after-hours', trackIds: ids }, { id: 'my-empty', trackIds: [] }]);
  assert.deepEqual(cleaned.map(p => p.id), ['my-mix', 'pl-after-hours', 'my-empty']);
  assert.deepEqual(cleaned[0].trackIds, ['local-123', song.id]);
  assert.deepEqual(cleaned[1].trackIds, realIds(ids));
  assert.deepEqual(realEntries({ 'rx-02': 4, [song.id]: 7 }), { [song.id]: 7 });
  assert.deepEqual(realTracks([{ id: 'rx-02' }, song]), [song]);
});

test('rank exact names first and match Unicode and single edits', () => {
  const index = indexLibrary([{ ...song, title: 'Tum Hi Ho Remix' }, song,
    { ...song, title: 'तुम ही हो' }]);
  assert.equal(localMatches(index, 'tum hi ho')[0], song);
  assert.equal(localMatches(index, 'तुम').length, 1);
  assert.equal(localMatches(index, 'Aashiquii').length, 3);
  assert.equal(localMatches(index, '!!!').length, 0);
});

test('suggestions prioritize prefixes, remove repeats and stop at five', () => {
  const matches = predict('tum', ['Tum', 'TUM HI HO', 'Tum 2', 'Tum 3', 'Tum 4', 'Tum 5'],
    [{ ...song, title: 'Only Tum' }, song], []);
  assert.equal(matches.length, 5);
  assert.deepEqual(matches[0], { value: song.title, label: 'Song' });
  assert.equal(matches[1].value, 'Tum 2');
  assert.equal(predict('arij', [], [song], [])[0].label, 'Artist');
  assert.equal(predict('aash', [], [song], [])[0].label, 'Album');
});

test('collapse compilation duplicates but keep remixes and different durations', () => {
  const compilation = { ...song, title: 'Tum Hi Ho (From "Aashiqui 2")',
    artist: 'Arijit Singh, Mithoon', duration: 261 };
  const remix = { ...song, title: 'Tum Hi Ho (Remix)' };
  const edit = { ...song, duration: 215 };
  assert.deepEqual(distinctRecordings([song, compilation, remix, edit]), [song, remix, edit]);
});

test('history keeps repeat listens but shows each track once in recent order', () => {
  const plays = ['b', 'a', 'b', 'c'].map(trackId => ({ trackId, playedAt: 1 }));
  assert.deepEqual(recentTracks(plays), ['b', 'a', 'c']);
  assert.equal(plays.length, 4);
  assert.deepEqual(rememberSearch(['hip hop', 'Jazz'], '  Hip   Hop '), ['Hip Hop', 'Jazz']);
  assert.deepEqual(rememberSearch(['Jazz'], ' '), ['Jazz']);
  const results = Array.from({ length: 100 }, (_, n) => String(n)).reduce(rememberSearch, []);
  assert.equal(results.length, 50);
  assert.equal(results.at(-1), '50');
});

test('a playlist keeps provider order and the selected playable index', () => {
  const online = { id: 'a', audioUrl: '/api/music/stream/a' };
  const archive = { id: 'b', source: 'archive', archiveIdentifier: 'recording' };
  const local = { id: 'c', source: 'local', audioUrl: 'blob:fixture' };
  const list = [{ ...online, metadataOnly: true }, online, { audioUrl: '' }, archive, local];
  assert.deepEqual(prepareQueue(list, 3), { tracks: [online, archive, local], index: 1 });
  assert.equal(prepareQueue(list, 0), null);
  assert.equal(prepareQueue(list, 2), null);
  assert.equal(prepareQueue(list, 6), null);
});

test('queue edits protect the playing song and shuffle never re-adds removed tracks', () => {
  const list = ['a', 'b', 'c', 'd', 'e'].map(id => ({ id }));
  assert.equal(moveUpcoming(list, 1, 2, -1), list);
  assert.equal(moveUpcoming(list, 1, 4, 1), list);
  assert.deepEqual(moveUpcoming(list, 1, 2, 1).map(t => t.id), ['a', 'b', 'd', 'c', 'e']);
  const mixed = shuffleUpcoming(list, 1, () => 0);
  assert.deepEqual(mixed.map(t => t.id), ['a', 'b', 'd', 'e', 'c']);
  mixed.splice(2, 1, { id: 'next' });
  assert.deepEqual(restoreUpcoming(mixed, 1, list).map(t => t.id), ['a', 'b', 'next', 'c', 'e']);
  assert.deepEqual(list.map(t => t.id), ['a', 'b', 'c', 'd', 'e']);
});
