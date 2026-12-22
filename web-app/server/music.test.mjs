import test from 'node:test';
import assert from 'node:assert/strict';
import { createServer } from 'node:http';
import { mapSongs, musicApi, videoChoices } from './music.mjs';
import { trackLink } from './soundcloud.mjs';

const song = {
  id: 's-123', type: 'song', title: 'Test',
  more_info: { rights: { code: '0' }, duration: '210', encrypted_media_url: 'opaque',
    artistMap: { primary_artists: [{ name: 'Artist' }] } },
};

test('only playable songs produce durable ID-based tracks', () => {
  const mapped = mapSongs([song, { ...song, id: '../bad' }, { ...song, type: 'album' },
    { ...song, more_info: { ...song.more_info, rights: { code: '1' } } },
    { ...song, more_info: { rights: { code: '0' } } }]);
  assert.equal(mapped.length, 1);
  assert.equal(mapped[0].audioUrl, '/api/music/stream/s-123');
  assert.equal(mapped[0].duration, 210);
  assert.equal(mapped[0].artist, 'Artist');
  assert.ok(!JSON.stringify(mapped).includes('opaque'));
});

test('YouTube choices exclude non-video cards and unsafe IDs', () => {
  const video = { videoId: 'abcdefghijk', title: { runs: [{ text: 'Music' }] } };
  const contents = [{ ad: {} }, { videoRenderer: video }, { videoRenderer: { ...video, videoId: '../' } }];
  const data = { contents: { twoColumnSearchResultsRenderer: { primaryContents: {
    sectionListRenderer: { contents: [{ itemSectionRenderer: { contents } }] },
  } } } };
  assert.deepEqual(videoChoices('<html>unavailable</html>'), []);
  const choices = videoChoices('var ytInitialData = ' + JSON.stringify(data) + ';</script>');
  assert.equal(choices.length, 1);
  assert.equal(choices[0].id, video.videoId);
});

test('scdl accepts only individual SoundCloud links and strips tracking parameters', () => {
  const good = 'https://soundcloud.com/my-artist/song';
  assert.equal(trackLink(good + '?utm_source=clipboard'), good);
  for (const bad of ['https://soundcloud.com.evil.com/x/y', good + '/other',
    'https://soundcloud.com/user/sets', 'file:///test', '--help']) assert.equal(trackLink(bad), undefined);
});

const request = globalThis.fetch;
async function withApi(t) {
  const server = createServer(musicApi);
  await new Promise(resolve => server.listen(0, '127.0.0.1', resolve));
  t.after(() => server.close());
  return 'http://127.0.0.1:' + server.address().port;
}

test('range playback passes through audio only from the authorized CDN', async t => {
  const base = await withApi(t);
  let url = 'https://web.saavncdn.com/audio.mp4';
  t.mock.method(globalThis, 'fetch', async (input, init) => {
    const endpoint = new URL(input);
    switch (endpoint.searchParams.get('__call')) {
      case 'song.getDetails': return Response.json({ songs: [song] });
      case 'song.generateAuthToken': return Response.json({ status: 'success', auth_url: url });
      default:
        assert.equal(input, 'https://web.saavncdn.com/audio.mp4');
        assert.equal(init.headers.Range, 'bytes=2-4');
        return new Response('abc', { status: 206, headers: {
          'Content-Type': 'audio/mp4', 'Content-Range': 'bytes 2-4/10',
        } });
    }
  });
  const stream = base + '/stream/s-123';
  const audio = await request(stream, { headers: { Range: 'bytes=2-4' } });
  assert.equal(audio.status, 206);
  assert.equal(audio.headers.get('Content-Range'), 'bytes 2-4/10');
  assert.equal(await audio.text(), 'abc');
  url = 'https://web.saavncdn.com.example.org/audio.mp4';
  assert.equal((await request(stream)).status, 404);
  assert.equal((await request(base + '/stream/other')).status, 404);
  assert.equal((await request(stream, { headers: { Range: 'invalid' } })).status, 416);
});

test('SoundCloud rejects cross-site requests before starting scdl', async t => {
  const base = await withApi(t);
  const result = await request(base + '/soundcloud', { method: 'POST',
    headers: { Origin: 'https://example.org', 'Content-Type': 'application/json' },
    body: JSON.stringify({ url: 'https://soundcloud.com/artist/song' }) });
  assert.equal(result.status, 403);
});
