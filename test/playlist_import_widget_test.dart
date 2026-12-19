import 'dart:io';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:revolvix/app/playlist_import.dart';
import 'package:revolvix/features/library/local_library.dart';
import 'package:revolvix/features/providers/provider_contracts.dart';

void main() {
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
      if (spotifyClientId.isNotEmpty) {
        expect(find.text('Continue with Spotify'), findsOneWidget);
        expect(find.text('Public Client ID'), findsNothing);
        return;
      }
      await tester.tap(find.text('Log in to Spotify'));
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
