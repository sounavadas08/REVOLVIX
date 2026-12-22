import test from 'node:test';
import assert from 'node:assert/strict';
import { createServer } from 'node:http';
import catalog from '../api/catalog.js';
import { mapHome, mapSongs, musicApi, videoChoices } from './music.mjs';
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
async function withApi(t, handler = musicApi) {
  const server = createServer(handler);
  await new Promise(resolve => server.listen(0, '127.0.0.1', resolve));
  t.after(() => server.close());
  return 'http://127.0.0.1:' + server.address().port;
}

test('Vercel handles Home and rewritten genre searches without exposing local commands', async t => {
  const base = await withApi(t, catalog);
  const playlist = { id: '42', title: 'Mix', type: 'playlist',
    image: 'https://c.saavncdn.com/mix_150x150.jpg', perma_url: 'https://www.jiosaavn.com/featured/mix/42' };
  const upstream = t.mock.method(globalThis, 'fetch', async input => {
    const params = new URL(input).searchParams;
    if (params.get('__call') === 'webapi.getLaunchData') return Response.json({ top_playlists: [playlist] });
    assert.equal(params.get('__call'), 'search.getPlaylistResults');
    assert.equal(params.get('q'), 'Hip Hop');
    assert.equal(params.get('n'), '40');
    return Response.json({ results: [playlist] });
  });
  for (const path of ['/api/music/home', '/api/catalog?musicPath=home']) {
    const home = await request(base + path).then(r => r.json());
    assert.equal(home[0].items[0].id, '42');
  }
  const result = await request(base + '/api/catalog?musicPath=playlists&q=Hip%20Hop&genre=1').then(r => r.json());
  assert.equal(result[0].cover, 'https://c.saavncdn.com/mix_500x500.jpg');
  assert.equal((await request(base + '/api/music/soundcloud', { method: 'POST' })).status, 405);
  assert.equal((await request(base + '/api/catalog?musicPath=soundcloud')).status, 404);
  assert.equal((await request(base + '/api/catalog?musicPath=../home')).status, 404);
  assert.equal(upstream.mock.callCount(), 3);
});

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
  const hosted = await withApi(t, catalog);
  const partial = await request(hosted + '/api/catalog?musicPath=stream%2Fs-123', { headers: { Range: 'bytes=2-4' } });
  assert.equal(partial.status, 206);
  assert.equal(partial.headers.get('Content-Range'), 'bytes 2-4/10');
  assert.equal(await partial.text(), 'abc');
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

test('launch shelves keep provider order and reject invalid or restricted entries', () => {
  const track = { ...song, perma_url: 'https://www.jiosaavn.com/song/example/1' };
  const album = { ...track, type: 'album', id: '12' };
  const chart = { ...album, type: 'playlist' };
  const rows = mapHome({
    new_trending: [track, track, { ...track, id: 'x', more_info: {} }],
    charts: [chart, { ...chart, id: '../12' }], new_albums: [album],
    top_playlists: Array.from({ length: 20 }, (_, i) => ({ ...chart, id: String(i) })),
  });
  assert.deepEqual(rows.map(s => s.title), ['Trending Now', 'Top Charts', 'New Releases', 'Editorial Playlists']);
  assert.deepEqual(rows.map(s => s.items.length), [1, 1, 1, 12]);
  assert.equal(rows[0].items[0].track.audioUrl, '/api/music/stream/s-123');
  assert.equal(rows[1].items[0].track, undefined);
  assert.ok(!JSON.stringify(rows).includes('opaque'));
});

test('radio uses the seed song to request a station and filters unavailable songs', async t => {
  const base = await withApi(t);
  t.mock.method(globalThis, 'fetch', async input => {
    const args = new URL(input).searchParams;
    if (args.get('__call') === 'webradio.createEntityStation') {
      assert.equal(args.get('pid'), 's-100');
      return Response.json({ stationid: 'test' });
    }
    assert.equal(args.get('stationid'), 'test');
    return Response.json({ 1: { song }, 2: { song: { ...song, more_info: {} } } });
  });
  const rows = await request(base + '/radio/s-100').then(r => r.json());
  assert.deepEqual(rows.map(t => t.id), ['jiosaavn:s-123']);
});

test('album and playlist requests verify identity and return playable songs', async t => {
  const base = await withApi(t);
  t.mock.method(globalThis, 'fetch', async input => {
    const args = new URL(input).searchParams;
    const id = args.get('__call') === 'playlist.getDetails' ? args.get('listid') : args.get('albumid');
    return Response.json({ id: id === '123' ? id : 'other', list: [song, { ...song, more_info: {} }, { ...song, id: 's-2' }] });
  });
  for (const kind of ['album', 'playlist']) {
    const rows = await request(base + '/' + kind + '/123').then(r => r.json());
    assert.deepEqual(rows.map(t => t.id), ['jiosaavn:s-123', 'jiosaavn:s-2']);
    assert.equal((await request(base + '/' + kind + '/456')).status, 404);
  }
});

test('genre browsing filters artist matches and returns real playlists with large covers', async t => {
  const base = await withApi(t);
  const playlist = {
    type: 'playlist', id: '42', title: 'Best of Rock', subtitle: '27 Songs',
    image: 'https://c.saavncdn.com/editorial/rock_150x150.jpg',
    perma_url: 'https://www.jiosaavn.com/featured/rock/123', more_info: song.more_info,
  };
  t.mock.method(globalThis, 'fetch', async input => {
    const params = new URL(input).searchParams;
    assert.equal(params.get('__call'), 'search.getPlaylistResults');
    assert.equal(params.get('q'), 'rock');
    return Response.json({ results: [playlist, playlist, null,
      { ...playlist, id: '../12' }, { ...playlist, id: '44', type: 'album' },
      { ...playlist, id: '45', title: 'Artist Hits - Rock King' },
      { ...playlist, id: '46', perma_url: 'https://www.jiosaavn.com.example.org/track' },
    ] });
  });
  const result = await request(base + '/playlists?q=%20rock%20&genre=1').then(r => r.json());
  assert.deepEqual(result, [{ id: '42', kind: 'playlist', title: 'Best of Rock', subtitle: '27 Songs',
    cover: 'https://c.saavncdn.com/editorial/rock_500x500.jpg' }]);
  const general = await request(base + '/playlists?q=rock').then(r => r.json());
  assert.deepEqual(general.map(item => item.id), ['42', '45']);
  assert.equal((await request(base + '/playlists?q=%20')).status, 400);
  assert.equal((await request(base + '/albums?q=' + 'a'.repeat(251))).status, 400);
});

test('album searches validate results and use safe artwork', async t => {
  const base = await withApi(t);
  const album = { id: '7', type: 'album', title: 'Record',
    image: 'https://c.saavncdn.com/000/cover-150x150.jpg', perma_url: 'https://www.jiosaavn.com/album/record/1' };
  t.mock.method(globalThis, 'fetch', async input => {
    const params = new URL(input).searchParams;
    assert.equal(params.get('__call'), 'search.getAlbumResults');
    if (params.get('q') === 'broken') return Response.json({});
    return Response.json({ results: [album, { ...album, id: '8', image: 'https://example.org/cover.jpg' }] });
  });
  const rows = await request(base + '/albums?q=record').then(r => r.json());
  assert.deepEqual(rows.map(x => x.cover), ['https://c.saavncdn.com/000/cover-500x500.jpg', '/revolvix-planet.png']);
  assert.equal((await request(base + '/albums?q=broken')).status, 502);
});
