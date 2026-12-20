import 'dart:io';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:revolvix/app/playlist_import.dart';
import 'package:revolvix/features/library/local_library.dart';
import 'package:revolvix/features/providers/provider_contracts.dart';

void main() {
  test('Spotify playlist links require the Spotify host and a playlist ID', () {
    const id = '1234567890123456789012';
    expect(
      spotifyPlaylistId('https://open.spotify.com/intl-en/playlist/$id?si=abc'),
      id,
    );
    expect(
      spotifyPlaylistId('https://open.spotify.com.example.org/playlist/$id'),
      isNull,
    );
    expect(spotifyPlaylistId('https://open.spotify.com/track/$id'), isNull);
    expect(
      spotifyPlaylistId('https://open.spotify.com/playlist/short'),
      isNull,
    );
  });
  testWidgets(
    'personal setup validates the ID and opens saved JioSaavn matches',
    (tester) async {
      final root = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('revolvix-import-'),
      ))!;
      addTearDown(() => root.delete(recursive: true));
      final library = (await tester.runAsync(() => LocalLibrary.open(root)))!;
      addTearDown(library.close);
      library.saveSetting(
        'saavn-imports.guest',
        jsonEncode({
          'import:1': {
            'name': 'My transfer',
            'skipped': 1,
            'songs': [
              {
                'title': 'Song',
                'artist': 'Artist',
                'album': 'Album',
                'id': '2',
              },
            ],
          },
        }),
      );
      CatalogItem? opened;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ListView(
              children: [
                PlaylistImports(
                  library: library,
                  owner: null,
                  search: (_) => fail('Unexpected search'),
                  onOpen: (_, _, songs) => opened = songs.single,
                ),
              ],
            ),
          ),
        ),
      );
      await tester.tap(find.text('My transfer'));
      expect(opened?.source, ProviderSource.jiosaavn);
      expect(opened?.externalId, '2');
      expect(find.text('Log in to Spotify'), findsNothing);
      await tester.tap(find.text('Save link'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Paste a full'), findsOneWidget);
      await tester.enterText(
        find.byType(TextField),
        'https://open.spotify.com/playlist/1234567890123456789012?si=test',
      );
      await tester.tap(find.text('Save link'));
      await tester.pumpAndSettle();
      expect(find.text('Open playlist in Spotify'), findsOneWidget);
      if (!spotifyImportEnabled) {
        expect(find.text('Import my playlist'), findsNothing);
        return;
      }
      if (spotifyClientId.isNotEmpty) return;
      await tester.enterText(
        find.byType(TextField),
        'https://open.spotify.com/playlist/1234567890123456789012',
      );
      await tester.tap(find.text('Import my playlist'));
      await tester.pumpAndSettle();
      expect(find.text('Public Client ID'), findsOneWidget);
      await tester.enterText(find.byType(TextFormField), 'invalid');
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      expect(find.textContaining('32-character'), findsOneWidget);
      expect(library.setting('spotify-public-id'), isNull);
    },
  );
}
