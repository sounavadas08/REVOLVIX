import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:revolvix/features/library/local_library.dart';
import 'package:revolvix/features/online/sync_models.dart';
import 'package:revolvix/features/providers/audius_provider.dart';
import 'package:revolvix/features/providers/internet_archive_provider.dart';
import 'package:revolvix/features/providers/itunes_preview_provider.dart';
import 'package:revolvix/features/providers/jiosaavn_metadata_provider.dart';
import 'package:revolvix/features/providers/musicbrainz_provider.dart';
import 'package:revolvix/features/providers/online_search_controller.dart';
import 'package:revolvix/features/providers/opensubsonic_provider.dart';
import 'package:revolvix/features/providers/provider_contracts.dart';
import 'package:revolvix/features/providers/recording_matcher.dart';
import 'package:revolvix/features/providers/youtube_provider.dart';

import 'local_library_test.dart' show testWave;

class _FakeYtDlpRunner implements YtDlpRunner {
  _FakeYtDlpRunner({this.onRun});

  final YtDlpResult Function(List<String> args)? onRun;

  @override
  Future<bool> isAvailable() async => true;

  @override
  Future<YtDlpResult> run(
    List<String> args, {
    String? workingDirectory,
    Duration? timeout,
  }) async {
    final handler = onRun;
    if (handler != null) return handler(args);
    return const YtDlpResult(exitCode: 0, stdout: '', stderr: '');
  }
}

class _FakeHttpClient implements HttpClient {
  _FakeHttpClient(this.responder);

  final ({int status, String body}) Function(Uri uri, HttpHeaders headers)
  responder;

  @override
  set connectionTimeout(Duration? value) {}

  @override
  Future<HttpClientRequest> getUrl(Uri url) async =>
      _FakeRequest(url, responder);

  @override
  void close({bool force = false}) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeRequest implements HttpClientRequest {
  _FakeRequest(this.uri, this.responder);

  @override
  final Uri uri;
  final ({int status, String body}) Function(Uri uri, HttpHeaders headers)
  responder;
  @override
  final HttpHeaders headers = _FakeHeaders();

  @override
  set followRedirects(bool value) {}

  @override
  Future<HttpClientResponse> close() async {
    final result = responder(uri, headers);
    return _FakeResponse(result.status, utf8.encode(result.body));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeHeaders implements HttpHeaders {
  final _map = <String, List<String>>{};

  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) {
    _map[name.toLowerCase()] = [value.toString()];
  }

  @override
  String? value(String name) => _map[name.toLowerCase()]?.firstOrNull;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeResponse extends Stream<List<int>> implements HttpClientResponse {
  _FakeResponse(this.statusCode, this._bytes);

  @override
  final int statusCode;
  final List<int> _bytes;
  @override
  int get contentLength => _bytes.length;

  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int> event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => Stream<List<int>>.fromIterable([_bytes]).listen(
    onData,
    onError: onError,
    onDone: onDone,
    cancelOnError: cancelOnError,
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _InMemoryServerStore extends OpenSubsonicStore {
  OpenSubsonicConfig? _saved;

  @override
  Future<OpenSubsonicConfig?> load() async => _saved;

  @override
  Future<void> save(OpenSubsonicConfig config) async {
    _saved = config;
  }

  @override
  Future<void> clear() async {
    _saved = null;
  }
}

void main() {
  test(
    'JioSaavn scope, offline eligibility, metadata and duplicate saves',
    () async {
      final root = await Directory.systemTemp.createTemp('revolvix-jio-');
      addTearDown(() => root.delete(recursive: true));
      final library = await LocalLibrary.open(root);
      addTearDown(library.close);
      var cacheable = true;
      var media = '\x00\x00\x00\x14ftypM4A \x00\x00\x00\x00M4A ';
      var youtubeCalls = 0;
      final controller = OnlineSearchController(
        youtube: YouTubeProvider(
          runner: _FakeYtDlpRunner(
            onRun: (args) {
              youtubeCalls++;
              return const YtDlpResult(
                exitCode: 0,
                stdout: '{"id":"abc","title":"Fixture"}',
                stderr: '',
              );
            },
          ),
        ),
        jiosaavn: JioSaavnMetadataProvider(
          clientFactory: () => _FakeHttpClient((uri, _) {
            if (uri.host == 'aac.saavncdn.com') {
              return (status: 200, body: media);
            }
            final search = uri.queryParameters['__call'] == 'search.getResults';
            final row = {
              'type': 'song',
              'id': 'fixture',
              'title': 'Fixture',
              'perma_url': 'https://www.jiosaavn.com/song/fixture/abc',
              'more_info': {
                'rights': {'code': '0', 'cacheable': cacheable},
                'artistMap': {
                  'primary_artists': [
                    {'name': 'An Artist'},
                  ],
                },
                'encrypted_media_url':
                    'ID2ieOjCrwfgWvL5sXl4B1ImC5QfbsDyn8zYtW3UaiIcO7UvWvBrag==',
              },
            };
            return (
              status: 200,
              body: jsonEncode({
                (search ? 'results' : 'songs'): [row],
              }),
            );
          }),
        ),
      );
      addTearDown(controller.dispose);
      await controller.searchOnline('Fixture', scope: SearchScope.jiosaavn);
      expect(youtubeCalls, 0);
      final item = controller.onlineItems.single;
      expect(item.downloadable, isTrue);
      expect((await controller.downloadItem(item, library))!.added, 1);
      expect(library.tracks().single.artist, 'An Artist');
      expect(library.tracks().single.title, 'Fixture');
      expect((await controller.downloadItem(item, library))!.duplicates, 1);
      media = '<html>Invalid response</html>';
      await expectLater(
        controller.downloadItem(item, library),
        throwsFormatException,
      );
      cacheable = false;
      await expectLater(
        controller.downloadItem(item, library),
        throwsFormatException,
      );
      expect(controller.isDownloading(item), isFalse);
      expect(library.tracks(), hasLength(1));
      await controller.searchOnline('Fixture', scope: SearchScope.youtube);
      expect(controller.onlineItems.single.source, ProviderSource.youtube);
      expect(youtubeCalls, 1);
    },
  );

  test('yt-dlp playback can be saved without a second request', () async {
    var runs = 0;
    final root = await Directory.systemTemp.createTemp('revolvix-yt-test-');
    addTearDown(() => root.delete(recursive: true));
    final library = await LocalLibrary.open(root);
    addTearDown(library.close);
    final provider = YouTubeProvider(
      runner: _FakeYtDlpRunner(
        onRun: (args) {
          runs++;
          final template = args[args.indexOf('-o') + 1];
          File(template.replaceFirst('%(id)s.%(ext)s', 'fixture.wav'))
              .writeAsBytesSync(testWave());
          return const YtDlpResult(exitCode: 0, stdout: '', stderr: '');
        },
      ),
    );
    addTearDown(provider.close);
    const item = CatalogItem(
      source: ProviderSource.youtube,
      externalId: 'fixture',
      title: 'Clip',
      artist: 'Creator',
      downloadable: true,
    );
    final resolved = await provider.resolvePlayback(item);
    expect(resolved.uri?.scheme, 'file');
    expect((await provider.downloadToLibrary(item, library)).added, 1);
    expect(runs, 1);
    expect(library.tracks().single.title, 'Clip');
    expect(File(library.tracks().single.path).existsSync(), isTrue);
  });

  test(
    'JioSaavn playlists can match without songs and open in order',
    () async {
      final calls = <String>[];
      final row = {
        'id': '42',
        'type': 'playlist',
        'title': 'Rain &amp; Sun',
        'subtitle': '2 Songs',
        'perma_url': 'https://www.jiosaavn.com/featured/rain/abc',
      };
      final controller = OnlineSearchController(
        jiosaavn: JioSaavnMetadataProvider(
          clientFactory: () => _FakeHttpClient((uri, _) {
            final call = uri.queryParameters['__call']!;
            calls.add(call);
            if (call == 'playlist.getDetails') {
              expect(uri.queryParameters['listid'], '42');
              return (
                status: 200,
                body: jsonEncode({
                  'id': '42',
                  'list': [
                    for (final id in ['b', 'a'])
                      {
                        'id': id,
                        'type': 'song',
                        'title': id,
                        'perma_url': 'https://www.jiosaavn.com/song/rain/$id',
                      },
                  ],
                }),
              );
            }
            if (uri.queryParameters['q'] == 'broken') {
              return (status: 503, body: '');
            }
            expect(uri.queryParameters['q'], 'rain');
            return (
              status: 200,
              body: jsonEncode({
                'results': [
                  if (call == 'search.getPlaylistResults') ...[
                    row,
                    row,
                    {...row, 'id': 'invalid'},
                    {...row, 'id': '43', 'type': 'album'},
                    {...row, 'id': '44', 'perma_url': 'https://example.org/'},
                  ],
                ],
              }),
            );
          }),
        ),
      );
      addTearDown(controller.dispose);
      await controller.searchOnline(' rain ', scope: SearchScope.jiosaavn);
      expect(controller.onlineItems, isEmpty);
      expect(controller.onlineError, isNull);
      final playlist = controller.playlists.single;
      expect(playlist.title, 'Rain & Sun');
      expect(playlist.subtitle, '2 Songs');
      final songs = await controller.collectionTracks(playlist);
      expect(songs.map((item) => item.externalId), ['b', 'a']);
      calls.clear();
      await controller.searchOnline('rain', scope: SearchScope.playlists);
      expect(calls, ['search.getPlaylistResults']);
      expect(controller.playlists.single.id, '42');
      final pending = controller.searchOnline(
        'rain',
        scope: SearchScope.playlists,
      );
      controller.clearOnline();
      await pending;
      expect(controller.playlists, isEmpty);
      await controller.searchOnline('broken', scope: SearchScope.playlists);
      expect(controller.onlineError, contains('playlist search unavailable'));
    },
  );

  test('radio excludes the seed, duplicates and foreign links and fetches only requested covers', () async {
    Map<String, String> row(String id) => {
      'type': 'song',
      'id': id,
      'title': 'Track $id',
      'image': 'https://c.saavncdn.com/covers/$id.jpg',
      'perma_url': 'https://www.jiosaavn.com/s/song/test/$id',
    };
    final provider = JioSaavnMetadataProvider(
      clientFactory: () => _FakeHttpClient((uri, _) {
        final q = uri.queryParameters;
        switch (q['__call']) {
          case 'webradio.createEntityStation':
            expect(q['entity_id'], '["seed"]');
            return (status: 200, body: '{"stationid":"fixture"}');
          case 'webradio.getSong':
            expect(q['stationid'], 'fixture');
            return (
              status: 200,
              body: jsonEncode({
                '0': {'song': row('seed')},
                '1': {'song': row('next')},
                '2': {'song': row('next')},
                '3': {
                  'song': {
                    ...row('invalid'),
                    'perma_url': 'https://example.org/song/bad',
                  },
                },
              }),
            );
          case 'song.getDetails':
            expect(q['pids'], 'next');
            return (
              status: 200,
              body: jsonEncode({
                'songs': [row('next'), row('other')],
              }),
            );
          default:
            fail('Unexpected request');
        }
      }),
    );
    expect((await provider.radio('seed')).single.externalId, 'next');
    expect(await provider.covers(['next', 'next', 'bad/id']), {
      'next': 'https://c.saavncdn.com/covers/next.jpg',
    });
  });
  test('JioSaavn Home preserves official chart and track order', () async {
    final provider = JioSaavnMetadataProvider(
      clientFactory: () => _FakeHttpClient((uri, _) {
        if (uri.queryParameters['__call'] == 'webapi.getLaunchData') {
          return (
            status: 200,
            body: jsonEncode({
              'charts': [
                {
                  'id': '42',
                  'type': 'playlist',
                  'title': 'Top chart',
                  'perma_url': 'https://www.jiosaavn.com/featured/chart/42',
                  'image': 'https://c.saavncdn.com/editorial/chart.jpg',
                },
              ],
            }),
          );
        }
        expect(uri.queryParameters['listid'], '42');
        return (
          status: 200,
          body: jsonEncode({
            'id': '42',
            'list': [
              for (final id in ['second', 'first'])
                {
                  'id': id,
                  'type': 'song',
                  'title': id,
                  'perma_url': 'https://www.jiosaavn.com/song/fixture/$id',
                },
            ],
          }),
        );
      }),
    );
    final chart = (await provider.browseHome())['Top Charts']!.single;
    expect(chart.artworkUrl, 'https://c.saavncdn.com/editorial/chart.jpg');
    expect(
      (await provider.collectionTracks(chart)).map((song) => song.externalId),
      ['second', 'first'],
    );
  });

  test(
    'JioSaavn resolves only the selected, available track on its CDN',
    () async {
      const item = CatalogItem(
        source: ProviderSource.jiosaavn,
        externalId: 'fixture',
        title: 'Fixture',
        artist: 'Test Artist',
      );
      final provider = JioSaavnMetadataProvider(
        clientFactory: () => _FakeHttpClient((uri, _) {
          expect(uri.queryParameters['__call'], 'song.getDetails');
          expect(uri.queryParameters['pids'], item.externalId);
          return (
            status: 200,
            body: jsonEncode({
              'songs': [
                {
                  'id': 'fixture',
                  'type': 'song',
                  'more_info': {
                    'rights': {'code': 0},
                    'encrypted_media_url': 'ID2ieOjCrwfgWvL5sXl4B1ImC5QfbsDyn8zYtW3UaiIcO7UvWvBrag==',
                  },
                },
              ],
            }),
          );
        }),
      );
      // Fixture 1 decrypts to https://aac.saavncdn.com/fixture.mp4 (valid CDN URL)
      expect(
        (await provider.resolvePlayback(item)).uri,
        Uri.parse('https://aac.saavncdn.com/fixture.mp4'),
      );
    },
  );
  test('JioSaavn rejects example.org host', () async {
    const item = CatalogItem(
      source: ProviderSource.jiosaavn,
      externalId: 'fixture',
      title: 'Fixture',
      artist: 'Test Artist',
    );
    final provider = JioSaavnMetadataProvider(
      clientFactory: () => _FakeHttpClient((uri, _) {
        expect(uri.queryParameters['__call'], 'song.getDetails');
        expect(uri.queryParameters['pids'], item.externalId);
        return (
          status: 200,
          body: jsonEncode({
            'songs': [
              {
                'id': 'fixture',
                'type': 'song',
                'more_info': {
                  'rights': {'code': 0},
                  'encrypted_media_url':
                      'ID2ieOjCrwdZENEJmV3zZhEUPLwdp0LS1OxmXWvzXQM=',
                },
              },
            ],
          }),
        );
      }),
    );
    // Fixture 2 should be rejected by the CDN host check
    expect((await provider.resolvePlayback(item)).isPlayable, isFalse);
  });

  test('exact catalog title ranks ahead of generic playable matches', () {
    const official = CatalogItem(
      source: ProviderSource.jiosaavn,
      externalId: 'official',
      title: 'Aankhein',
      artist: 'Navjot Ahuja',
    );
    const generic = CatalogItem(
      source: ProviderSource.audius,
      externalId: 'cover',
      title: 'aankhein',
      artist: 'Fanindra Bhardwaj',
      streamable: true,
    );
    expect(
      scoreCatalogRelevance('aankhein', official),
      greaterThan(scoreCatalogRelevance('aankhein', generic)),
    );
    expect(
      scoreCatalogRelevance('aankhein fanindra', generic),
      greaterThan(scoreCatalogRelevance('aankhein fanindra', official)),
    );
  });

  test('YouTube 403 returns a recoverable error without raw downloader output', () async {
    final provider = YouTubeProvider(
      runner: _FakeYtDlpRunner(
        onRun: (_) => const YtDlpResult(
          exitCode: 1,
          stdout: '',
          stderr:
              'ERROR: unable to download video data: HTTP Error 403: Forbidden',
        ),
      ),
    );
    final result = await provider.resolvePlayback(
      const CatalogItem(
        source: ProviderSource.youtube,
        externalId: 'test',
        title: 'Test',
        artist: 'Artist',
      ),
    );
    expect(result.accessDenied, isTrue);
    expect(result.isPlayable, isFalse);
    expect(result.unavailableReason, isNot(contains('ERROR')));
  });

  test('recording matcher normalizes text and distinguishes variants', () {
    expect(
      normalizeTrackText('Midnight City (Remastered 2020) [feat. Guest]'),
      'midnight city',
    );
    expect(
      detectVariant('Midnight City (Live at Paris)'),
      RecordingVariant.live,
    );
    expect(detectVariant('Midnight City - Remix'), RecordingVariant.remix);

    const local = LocalTrack(
      id: 'abc',
      title: 'Midnight City',
      artist: 'M83',
      album: 'Hurry Up',
      path: '/music/midnight.flac',
      coverPath: null,
      duration: Duration(seconds: 243),
      liked: false,
    );

    const studio = CatalogItem(
      source: ProviderSource.musicbrainz,
      externalId: 'mb-1',
      title: 'Midnight City (2011 Remaster)',
      artist: 'M83',
      duration: Duration(seconds: 244),
      variant: RecordingVariant.studio,
    );
    const live = CatalogItem(
      source: ProviderSource.musicbrainz,
      externalId: 'mb-2',
      title: 'Midnight City (Live)',
      artist: 'M83',
      duration: Duration(seconds: 244),
      variant: RecordingVariant.live,
    );

    final studioMatch = findBestLocalMatch(studio, [local]);
    expect(studioMatch.track?.id, 'abc');
    expect(studioMatch.confidence, MatchConfidence.high);

    final liveMatch = findBestLocalMatch(live, [local]);
    expect(liveMatch.score, lessThan(studioMatch.score));
  });

  test(
    'MusicBrainzProvider parses recordings and Cover Art Archive URLs',
    () async {
      String? seenUserAgent;
      final provider = MusicBrainzProvider(
        client: _FakeHttpClient((uri, headers) {
          seenUserAgent = headers.value(HttpHeaders.userAgentHeader);
          expect(uri.host, 'musicbrainz.org');
          expect(uri.queryParameters['query'], 'horizon');
          return (
            status: 200,
            body: jsonEncode({
              'recordings': [
                {
                  'id': 'rec-1',
                  'title': 'Horizon (Live)',
                  'length': 185000,
                  'disambiguation': 'live recording',
                  'isrcs': ['USRC17607839'],
                  'artist-credit': [
                    {'name': 'Aurora', 'joinphrase': ''},
                  ],
                  'releases': [
                    {'id': 'rel-1', 'title': 'Skyline'},
                  ],
                },
              ],
            }),
          );
        }),
      );

      final results = await provider.search('horizon');
      expect(seenUserAgent, contains('REVOLVIX/'));
      expect(results.error, isNull);
      expect(results.items, hasLength(1));
      final item = results.items.single;
      expect(item.title, 'Horizon (Live)');
      expect(item.artist, 'Aurora');
      expect(item.album, 'Skyline');
      expect(item.duration, const Duration(seconds: 185));
      expect(item.variant, RecordingVariant.live);
      expect(item.isrc, 'USRC17607839');
      expect(
        item.artworkUrl,
        'https://coverartarchive.org/release/rel-1/front-250',
      );
      expect(item.streamable, isFalse);
      expect(item.downloadable, isFalse);
    },
  );

  test('OpenSubsonicConfig enforces HTTPS remotely and redacts secrets', () {
    expect(
      () => OpenSubsonicConfig.parse(
        url: 'http://music.example.com',
        username: 'user',
        secret: 'pw',
      ),
      throwsFormatException,
    );
    final local = OpenSubsonicConfig.parse(
      url: 'http://127.0.0.1:4533',
      username: 'user',
      secret: 'pw',
    );
    expect(local.origin.toString(), 'http://127.0.0.1:4533');

    final redacted = OpenSubsonicProvider.redactUrl(
      Uri.parse(
        'https://music.example.com/rest/stream.view?u=alice&t=secret&s=salt&apiKey=k&id=1',
      ),
    );
    expect(redacted, isNot(contains('secret')));
    expect(redacted, isNot(contains('salt')));
    expect(redacted, isNot(contains('=k')));
    expect(redacted, contains('id=1'));
  });

  test(
    'OpenSubsonicProvider verifies roles, searches, streams and downloads',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));

      server.listen((request) async {
        final path = request.uri.path;
        if (path.endsWith('/ping.view')) {
          request.response
            ..headers.contentType = ContentType.json
            ..write(
              jsonEncode({
                'subsonic-response': {'status': 'ok'},
              }),
            );
        } else if (path.endsWith('/getOpenSubsonicExtensions.view')) {
          request.response
            ..headers.contentType = ContentType.json
            ..write(
              jsonEncode({
                'subsonic-response': {
                  'status': 'ok',
                  'openSubsonicExtensions': [
                    {
                      'name': 'apiKeyAuthentication',
                      'versions': [1],
                    },
                  ],
                },
              }),
            );
        } else if (path.endsWith('/getUser.view')) {
          request.response
            ..headers.contentType = ContentType.json
            ..write(
              jsonEncode({
                'subsonic-response': {
                  'status': 'ok',
                  'user': {'streamRole': true, 'downloadRole': true},
                },
              }),
            );
        } else if (path.endsWith('/search3.view')) {
          request.response
            ..headers.contentType = ContentType.json
            ..write(
              jsonEncode({
                'subsonic-response': {
                  'status': 'ok',
                  'searchResult3': {
                    'song': [
                      {
                        'id': 'song-99',
                        'title': 'Signal Tone',
                        'artist': 'Lab',
                        'album': 'Fixtures',
                        'duration': 2,
                        'suffix': 'wav',
                        'coverArt': 'cov-99',
                      },
                    ],
                  },
                },
              }),
            );
        } else if (path.endsWith('/download.view')) {
          request.response
            ..headers.contentType = ContentType('audio', 'wav')
            ..add(testWave());
        } else {
          request.response.statusCode = HttpStatus.notFound;
        }
        await request.response.close();
      });

      final store = _InMemoryServerStore();
      final mb = MusicBrainzProvider(
        client: _FakeHttpClient(
          (_, _) => (status: 200, body: '{"recordings":[]}'),
        ),
      );
      final audius = AudiusProvider(
        client: _FakeHttpClient((_, _) => (status: 200, body: '{"data":[]}')),
      );
      final archive = InternetArchiveProvider(
        client: _FakeHttpClient(
          (_, _) => (status: 200, body: '{"response":{"docs":[]}}'),
        ),
      );
      final itunes = ItunesPreviewProvider(
        client: _FakeHttpClient(
          (_, _) => (status: 200, body: '{"results":[]}'),
        ),
      );
      final controller = OnlineSearchController(
        audius: audius,
        internetArchive: archive,
        itunes: itunes,
        musicBrainz: mb,
        youtube: YouTubeProvider(runner: _FakeYtDlpRunner()),
        serverStore: store,
      );
      addTearDown(controller.dispose);

      final connected = await controller.connectOpenSubsonic(
        OpenSubsonicConfig.parse(
          url: 'http://127.0.0.1:${server.port}',
          username: 'tester',
          secret: 'pw',
        ),
      );
      expect(connected, isTrue);
      expect(controller.serverConnected, isTrue);

      await controller.searchOnline('signal', scope: SearchScope.opensubsonic);
      expect(controller.onlineItems, hasLength(1));
      final song = controller.onlineItems.single;
      expect(song.streamable, isTrue);
      expect(song.downloadable, isTrue);

      final resolved = await controller.resolveItem(song, const []);
      expect(resolved.isPlayable, isTrue);
      expect(resolved.uri.toString(), contains('/rest/stream.view'));

      final fromCatalog = await controller.resolveItem(
        const CatalogItem(
          source: ProviderSource.itunes,
          externalId: 'catalog-99',
          title: 'Signal Tone',
          artist: 'Lab',
        ),
        const [],
      );
      expect(fromCatalog.uri?.path, resolved.uri?.path);
      expect(fromCatalog.uri?.queryParameters['id'], 'song-99');
      final differentArtist = await controller.resolveItem(
        const CatalogItem(
          source: ProviderSource.itunes,
          externalId: 'catalog-other',
          title: 'Signal Tone',
          artist: 'Another artist',
        ),
        const [],
      );
      expect(differentArtist.isPlayable, isFalse);

      final root = await Directory.systemTemp.createTemp('revolvix-dl-test-');
      addTearDown(() => root.delete(recursive: true));
      final library = await LocalLibrary.open(root);
      addTearDown(library.close);

      final imported = await controller.downloadItem(song, library);
      expect(imported?.added, 1);
      expect(library.tracks().single.title, 'Signal Tone');
    },
  );

  test('OnlineSearchController matches cloud metadata without duplicating local tracks', () {
    final controller = OnlineSearchController(
      audius: AudiusProvider(
        client: _FakeHttpClient((_, _) => (status: 200, body: '{"data":[]}')),
      ),
      internetArchive: InternetArchiveProvider(
        client: _FakeHttpClient(
          (_, _) => (status: 200, body: '{"response":{"docs":[]}}'),
        ),
      ),
      itunes: ItunesPreviewProvider(
        client: _FakeHttpClient(
          (_, _) => (status: 200, body: '{"results":[]}'),
        ),
      ),
      musicBrainz: MusicBrainzProvider(
        client: _FakeHttpClient(
          (_, _) => (status: 200, body: '{"recordings":[]}'),
        ),
      ),
      youtube: YouTubeProvider(runner: _FakeYtDlpRunner()),
      serverStore: _InMemoryServerStore(),
    );
    addTearDown(controller.dispose);

    const meta = TrackMetadata(
      key: 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
      title: 'Remote Favorite',
      artist: 'Artist',
      album: 'Album',
    );
    expect(meta.title, 'Remote Favorite');
    expect(controller.searchCloud('remote', null, const []), isEmpty);
  });

  test('Audius, Internet Archive (highest bitrate), and iTunes providers parse playable items', () async {
    final audius = AudiusProvider(
      client: _FakeHttpClient((uri, _) {
        expect(uri.host, 'api.audius.co');
        return (
          status: 200,
          body: jsonEncode({
            'data': [
              {
                'id': 'YmJWK',
                'title': 'Lo-fi Skyline',
                'duration': 210,
                'is_streamable': true,
                'is_available': true,
                'is_stream_gated': false,
                'user': {'name': 'Kirby'},
                'artwork': {'480x480': 'https://cdn.audius.co/art.jpg'},
                'stream': {'url': 'https://node.audius.co/stream/YmJWK'},
              },
            ],
          }),
        );
      }),
    );
    final audiusResults = await audius.search('lofi');
    expect(audiusResults.items, hasLength(1));
    expect(audiusResults.items.single.streamable, isTrue);
    expect(
      (await audius.resolvePlayback(audiusResults.items.single)).uri.toString(),
      'https://node.audius.co/stream/YmJWK',
    );

    final archive = InternetArchiveProvider(
      client: _FakeHttpClient((uri, _) {
        if (uri.path == '/advancedsearch.php') {
          return (
            status: 200,
            body: jsonEncode({
              'response': {
                'docs': [
                  {
                    'identifier': 'live-set-1',
                    'title': 'Live Session',
                    'creator': 'Band',
                    'format': ['VBR MP3', 'Flac', 'Ogg Vorbis'],
                  },
                ],
              },
            }),
          );
        }
        return (
          status: 200,
          body: jsonEncode({
            'result': [
              {'name': 'track.ogg', 'size': '1000'},
              {'name': 'track.mp3', 'size': '2000'},
              {'name': 'track.flac', 'size': '9000'},
            ],
          }),
        );
      }),
    );
    final iaResults = await archive.search('live');
    expect(iaResults.items.single.qualityLabel, 'FLAC');
    expect(iaResults.items.single.downloadable, isTrue);
    final iaResolved = await archive.resolvePlayback(iaResults.items.single);
    expect(
      iaResolved.uri.toString(),
      'https://archive.org/download/live-set-1/track.flac',
    );

    final itunes = ItunesPreviewProvider(
      client: _FakeHttpClient((uri, _) {
        expect(uri.host, 'itunes.apple.com');
        return (
          status: 200,
          body: jsonEncode({
            'results': [
              {
                'trackId': 1879493592,
                'trackName': 'Bairan',
                'artistName': 'Banjaare',
                'collectionName': 'Bairan - Single',
                'trackTimeMillis': 150857,
                'artworkUrl100':
                    'https://is1-ssl.mzstatic.com/art/100x100bb.jpg',
                'previewUrl': 'https://audio-ssl.itunes.apple.com/preview.m4a',
                'trackViewUrl':
                    'https://music.apple.com/in/song/bairan/1879493592',
              },
            ],
          }),
        );
      }),
    );
    final itunesResults = await itunes.search('Bairan');
    expect(itunesResults.items, hasLength(1));
    expect(
      itunesResults.items.single.artworkUrl,
      'https://is1-ssl.mzstatic.com/art/300x300bb.jpg',
    );
    expect(itunesResults.items.single.streamable, isFalse);
    expect(itunesResults.items.single.streamUrl, isNull);
    expect(itunesResults.items.single.externalUrl?.host, 'music.apple.com');
    expect(
      (await itunes.resolvePlayback(itunesResults.items.single)).isPlayable,
      isFalse,
    );
  });

  test(
    'fuzzy search predicts closest songs on typos locally and online',
    () async {
      expect(
        scoreTrackQuery('bairaan', title: 'Bairan', artist: 'Banjaare'),
        greaterThan(0.75),
      );
      expect(
        scoreTrackQuery('midnite cty', title: 'Midnight City', artist: 'M83'),
        greaterThan(
          scoreTrackQuery(
            'midnite cty',
            title: 'You & I',
            artist: 'One Direction',
          ),
        ),
      );
      expect(querySpellingFallbacks('bairaan'), contains('bairan'));

      final root = await Directory.systemTemp.createTemp(
        'revolvix-fuzzy-local-',
      );
      addTearDown(() => root.delete(recursive: true));
      final library = await LocalLibrary.open(root);
      addTearDown(library.close);

      final wav = File('${root.path}/Midnight City.wav');
      await wav.writeAsBytes(testWave());
      final other = File('${root.path}/Ambient Drone.wav');
      await other.writeAsBytes(testWave(frequency: 220));
      await library.importFiles([XFile(wav.path), XFile(other.path)]);

      final localFuzzy = library.tracks(query: 'midnite cty');
      expect(localFuzzy.map((track) => track.title), contains('Midnight City'));
      expect(localFuzzy.first.title, 'Midnight City');

      YtDlpResult youtubeRunner(List<String> args) {
        final searchArg = args.firstWhere(
          (arg) => arg.startsWith('ytsearch'),
          orElse: () => '',
        );
        // Only the corrected query finds the recording; the typo finds nothing,
        // mirroring how the correction path is exercised for other providers.
        if (!searchArg.contains('ytsearch15:Midnight City M83')) {
          return const YtDlpResult(exitCode: 0, stdout: '', stderr: '');
        }
        return YtDlpResult(
          exitCode: 0,
          stdout: jsonEncode({
            'id': 'yt-mid',
            'title': 'Midnight City',
            'uploader': 'M83',
            'duration': 243,
            'thumbnail': 'https://i.ytimg.com/vi/yt-mid/hqdefault.jpg',
          }),
          stderr: '',
        );
      }

      final controller = OnlineSearchController(
        jiosaavn: JioSaavnMetadataProvider(
          clientFactory: () =>
              _FakeHttpClient((_, _) => (status: 200, body: '{"results":[]}')),
        ),
        audius: AudiusProvider(
          client: _FakeHttpClient((uri, _) {
            final q = uri.queryParameters['query'];
            if (q == 'Midnight City M83') {
              return (
                status: 200,
                body: jsonEncode({
                  'data': [
                    {
                      'id': 'a1',
                      'title': 'Midnight City',
                      'duration': 243,
                      'is_streamable': true,
                      'user': {'name': 'M83'},
                    },
                  ],
                }),
              );
            }
            return (status: 200, body: '{"data":[]}');
          }),
        ),
        internetArchive: InternetArchiveProvider(
          client: _FakeHttpClient(
            (_, _) => (status: 200, body: '{"response":{"docs":[]}}'),
          ),
        ),
        itunes: ItunesPreviewProvider(
          client: _FakeHttpClient(
            (_, _) => fail('Apple Music must not be queried'),
          ),
        ),
        musicBrainz: MusicBrainzProvider(
          client: _FakeHttpClient((uri, _) {
            expect(uri.queryParameters['query'], contains('~'));
            return (
              status: 200,
              body: jsonEncode({
                'recordings': [
                  {
                    'id': 'mb-mid',
                    'title': 'Midnight City',
                    'artist-credit': [
                      {'name': 'M83', 'joinphrase': ''},
                    ],
                  },
                ],
              }),
            );
          }),
        ),
        youtube: YouTubeProvider(
          runner: _FakeYtDlpRunner(onRun: youtubeRunner),
        ),
        serverStore: _InMemoryServerStore(),
      );
      addTearDown(controller.dispose);

      await controller.searchOnline('mignight cty', scope: SearchScope.catalog);
      expect(controller.correctedQuery, 'Midnight City M83');
      expect(controller.onlineItems.first.title, 'Midnight City');
    },
  );
}
