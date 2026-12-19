import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:revolvix/features/providers/spotify_import.dart';
import 'package:revolvix/features/providers/provider_contracts.dart';

void main() {
  test(
    'PKCE callback, playlist pagination, ownership and ordered transfer',
    () async {
      late Uri auth;
      final track = {
        'type': 'track',
        'artists': [
          {'name': 'Artist'},
        ],
      };
      http.Response json(Map data) => http.Response(jsonEncode(data), 200);
      final client = MockClient((r) async {
        if (r.url.host == 'accounts.spotify.com') {
          expect(r.url.path, '/api/token');
          expect(
            r.bodyFields['redirect_uri'],
            auth.queryParameters['redirect_uri'],
          );
          expect(r.bodyFields['code'], 'good');
          final proof = sha256.convert(
            ascii.encode(r.bodyFields['code_verifier']!),
          );
          expect(
            base64Url.encode(proof.bytes).replaceAll('=', ''),
            auth.queryParameters['code_challenge'],
          );
          return json({'access_token': 'test'});
        }
        expect(r.url.host, 'api.spotify.com');
        expect(r.headers['Authorization'], 'Bearer test');
        final first = r.url.queryParameters['offset'] == '0';
        return switch (r.url.path) {
          '/v1/me' => json({'id': 'me'}),
          '/v1/me/playlists' => json({
            'next': first ? 'more' : null,
            'items': [
              {
                'id': first ? 'mine' : 'other',
                'name': 'List',
                'owner': {'id': first ? 'me' : 'you'},
              },
            ],
          }),
          '/v1/playlists/mine/items' => json({
            'next': first ? 'more' : null,
            'items': first
                ? [
                    {
                      'item': {...track, 'name': 'One'},
                    },
                    null,
                    {
                      'item': {'type': 'episode'},
                    },
                  ]
                : [
                    {
                      'track': {...track, 'name': 'Two'},
                    },
                    {
                      'item': {...track, 'name': 'One'},
                    },
                    {
                      'item': {...track, 'name': 'Local', 'is_local': true},
                    },
                  ],
          }),
          _ => fail('Unexpected Spotify endpoint'),
        };
      });
      final session = SpotifyImport('public', client: client);
      addTearDown(session.close);
      Future<void> redirect() async {
        final params = auth.queryParameters;
        final callback = Uri.parse(params['redirect_uri']!);
        expect(callback.host, '127.0.0.1');
        expect(
          (await http.get(
            callback.replace(
              queryParameters: {'state': 'invalid', 'code': 'wrong'},
            ),
          )).statusCode,
          400,
        );
        await http.get(
          callback.replace(
            queryParameters: {'state': params['state']!, 'code': 'good'},
          ),
        );
      }

      final lists = await session.login(
        open: (uri) async {
          auth = uri;
          unawaited(redirect());
          return true;
        },
      );
      expect(lists.map((p) => p.owned), [true, false]);
      Future<SearchResults> search(String query) async {
        final title = query.split(' ').first;
        if (title == 'One') {
          await Future<void>.delayed(const Duration(milliseconds: 15));
        }
        return SearchResults(
          source: ProviderSource.jiosaavn,
          items: [
            CatalogItem(
              source: ProviderSource.jiosaavn,
              externalId: title,
              title: title,
              artist: 'Artist',
              streamable: true,
            ),
          ],
        );
      }

      await expectLater(
        session.transfer('other', search, (_) {}),
        throwsA(isA<ImportFailure>()),
      );
      final result = await session.transfer('mine', search, (_) {});
      expect(result.songs.map((s) => s.title), ['One', 'Two', 'One']);
      expect(result.skipped, 3);
    },
  );

  test('reject other providers, wrong artists, versions and durations', () {
    const song = CatalogItem(
      source: ProviderSource.jiosaavn,
      externalId: '1',
      title: 'गीत',
      artist: 'Singer, Other',
      streamable: true,
      duration: Duration(seconds: 200),
    );
    expect(matchSaavn('गीत', 'Singer', 200000, [song]), song);
    expect(matchSaavn('गीत', 'Singer', 230000, [song]), isNull);
    expect(matchSaavn('गीत', 'Someone', 200000, [song]), isNull);
    expect(matchSaavn('गीत (Live)', 'Singer', 200000, [song]), isNull);
    expect(
      matchSaavn('गीत', 'Singer', 200000, [
        const CatalogItem(
          source: ProviderSource.youtube,
          externalId: '2',
          title: 'गीत',
          artist: 'Singer',
          streamable: true,
        ),
      ]),
      isNull,
    );
  });
}
