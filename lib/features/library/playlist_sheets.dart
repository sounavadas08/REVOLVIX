import 'package:material_ui/material_ui.dart';

import '../../design_system/liquid_glass.dart';
import '../playback/playback_controller.dart';
import 'local_library.dart';

/// Prompts to create a local playlist and returns the created entity.
Future<LocalPlaylist?> showCreatePlaylistDialog(
  BuildContext context,
  LocalLibrary library,
) async {
  final controller = TextEditingController();
  final name = await showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('New playlist'),
      content: TextField(
        controller: controller,
        autofocus: true,
        textInputAction: TextInputAction.done,
        decoration: const InputDecoration(labelText: 'Playlist name'),
        onSubmitted: (value) => Navigator.pop(context, value),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, controller.text),
          child: const Text('Create'),
        ),
      ],
    ),
  );
  controller.dispose();
  if (name == null || name.trim().isEmpty) return null;
  return library.createPlaylist(name.trim());
}

/// Shows a bottom sheet to add [track] to an existing or new playlist.
Future<void> showAddToPlaylistSheet(
  BuildContext context, {
  required LocalLibrary library,
  required LocalTrack track,
  VoidCallback? onChanged,
  void Function(String message)? onNotice,
}) async {
  await showGlassSheet(
    context: context,
    useSafeArea: true,

    builder: (sheetContext) => StatefulBuilder(
      builder: (context, setModalState) {
        final playlists = library.playlists();
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: TrackArtwork(
                  size: 40,
                  path: track.coverPath,
                  radius: 10,
                ),
                title: const Text(
                  'Add to playlist',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: Text(
                  track.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const Divider(height: 1, color: Color(0x1fffffff)),
              ListTile(
                leading: Icon(
                  Icons.add_circle_outline_rounded,
                  color: Theme.of(context).colorScheme.primary,
                ),
                title: const Text('Create new playlist'),
                onTap: () async {
                  final created = await showCreatePlaylistDialog(
                    context,
                    library,
                  );
                  if (created == null) return;
                  library.addTrackToPlaylist(created.id, track.id);
                  onChanged?.call();
                  if (sheetContext.mounted) Navigator.pop(sheetContext);
                  onNotice?.call('Added ${track.title} to ${created.name}.');
                },
              ),
              if (playlists.isEmpty)
                Padding(
                  padding: EdgeInsets.fromLTRB(20, 8, 20, 22),
                  child: Text(
                    'No playlists yet. Create one above.',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                )
              else
                Flexible(
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: playlists.length,
                    itemBuilder: (context, i) {
                      final pl = playlists[i];
                      return ListTile(
                        leading: TrackArtwork(
                          size: 38,
                          path: pl.coverPath,
                          radius: 9,
                        ),
                        title: Text(pl.name),
                        subtitle: Text(
                          '${pl.trackCount} ${pl.trackCount == 1 ? 'track' : 'tracks'}',
                          style: TextStyle(
                            color: Theme.of(context)
                                .colorScheme
                                .onSurfaceVariant,
                          ),
                        ),
                        onTap: () {
                          library.addTrackToPlaylist(pl.id, track.id);
                          onChanged?.call();
                          Navigator.pop(sheetContext);
                          onNotice?.call('Added ${track.title} to ${pl.name}.');
                        },
                      );
                    },
                  ),
                ),
            ],
          ),
        );
      },
    ),
  );
}

/// Shows contextual actions for a local track (play next, queue, like, playlist, info).
Future<void> showTrackActionsSheet(
  BuildContext context, {
  required LocalTrack track,
  required List<LocalTrack> queueContext,
  required int indexInContext,
  required LocalLibrary library,
  required PlaybackController playback,
  required bool isLiked,
  required VoidCallback onToggleLike,
  VoidCallback? onOpenLyrics,
  VoidCallback? onPlay,
  VoidCallback? onLibraryChanged,
  void Function(String message)? onNotice,
  String? playlistId,
  VoidCallback? onRemovedFromPlaylist,
}) async {
  await showGlassSheet(
    context: context,
    useSafeArea: true,

    isScrollControlled: true,
    builder: (sheetContext) => SafeArea(
      child: ListView(
        shrinkWrap: true,
        children: [
          ListTile(
            leading: TrackArtwork(size: 46, path: track.coverPath, radius: 10),
            title: Text(
              track.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            subtitle: Text(
              [
                if (track.detail.isNotEmpty) track.detail,
                track.formatLabel,
              ].join(' · '),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          const Divider(height: 1, color: Color(0x1fffffff)),
          ListTile(
            leading: const Icon(Icons.play_arrow_rounded),
            title: const Text('Play now'),
            onTap: () {
              Navigator.pop(sheetContext);
              if (onPlay != null) {
                onPlay();
              } else {
                playback.playTracks(queueContext, indexInContext);
              }
            },
          ),
          ListTile(
            leading: const Icon(Icons.playlist_play_rounded),
            title: const Text('Play next'),
            onTap: () {
              Navigator.pop(sheetContext);
              playback.playNext(track);
              onNotice?.call('${track.title} will play next.');
            },
          ),
          ListTile(
            leading: const Icon(Icons.add_to_queue_rounded),
            title: const Text('Add to queue'),
            onTap: () {
              Navigator.pop(sheetContext);
              playback.addToQueue(track);
              onNotice?.call('Added ${track.title} to queue.');
            },
          ),
          ListTile(
            leading: Icon(
              isLiked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
              color: Theme.of(context).colorScheme.primary,
            ),
            title: Text(isLiked ? 'Remove from liked songs' : 'Like song'),
            onTap: () {
              Navigator.pop(sheetContext);
              onToggleLike();
            },
          ),
          ListTile(
            leading: const Icon(Icons.playlist_add_rounded),
            title: const Text('Add to playlist'),
            onTap: () async {
              Navigator.pop(sheetContext);
              await showAddToPlaylistSheet(
                context,
                library: library,
                track: track,
                onChanged: onLibraryChanged,
                onNotice: onNotice,
              );
            },
          ),
          if (onOpenLyrics != null)
            ListTile(
              leading: const Icon(Icons.lyrics_outlined),
              title: const Text('Lyrics'),
              onTap: () {
                Navigator.pop(sheetContext);
                onOpenLyrics();
              },
            ),
          if (playlistId != null)
            ListTile(
              leading: const Icon(Icons.remove_circle_outline_rounded),
              title: const Text('Remove from this playlist'),
              onTap: () {
                library.removeTrackFromPlaylist(playlistId, track.id);
                Navigator.pop(sheetContext);
                onRemovedFromPlaylist?.call();
                onLibraryChanged?.call();
              },
            ),
        ],
      ),
    ),
  );
}
