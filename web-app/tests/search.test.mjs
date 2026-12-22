import test from 'node:test';
import assert from 'node:assert/strict';
import { distinctRecordings, indexLibrary, localMatches, predict } from '../src/utils/search.ts';

const song = { id: 'jiosaavn:1', title: 'Tum Hi Ho', artist: 'Mithoon, Arijit Singh',
  album: 'Aashiqui 2', genre: 'Hindi', duration: 262 };

test('search excludes saved iTunes previews without changing the library', () => {
  const tracks = [song, { ...song, id: 'itunes:1' }];
  assert.deepEqual(localMatches(indexLibrary(tracks), 'Tum Hi'), [song]);
  assert.equal(tracks.length, 2);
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
