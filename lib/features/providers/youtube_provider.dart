import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import '../library/local_library.dart';
import 'provider_contracts.dart';
import 'recording_matcher.dart';

/// Output from executing a yt-dlp command.
class YtDlpResult {
  const YtDlpResult({
    required this.exitCode,
    required this.stdout,
    required this.stderr,
  });

  final int exitCode;
  final String stdout;
  final String stderr;

  bool get isSuccess => exitCode == 0;
}

/// Abstract runner for invoking yt-dlp at the platform boundary.
abstract interface class YtDlpRunner {
  Future<bool> isAvailable();
  Future<YtDlpResult> run(
    List<String> args, {
    String? workingDirectory,
    Duration? timeout,
  });
}

/// System process runner for yt-dlp.
/// Checks configured path, PATH, and known install locations on Windows/POSIX.
class ProcessYtDlpRunner implements YtDlpRunner {
  ProcessYtDlpRunner({this._customExecutablePath});

  final String? _customExecutablePath;
  String? _resolvedExecutable;

  static const _defaultTimeout = Duration(seconds: 45);

  /// Candidate executable names and locations based on platform.
  List<String> get _candidatePaths {
    if (_customExecutablePath != null && _customExecutablePath.isNotEmpty) {
      return [_customExecutablePath];
    }
    if (Platform.isWindows) {
      final userProfile = Platform.environment['USERPROFILE'] ?? '';
      final localAppData = Platform.environment['LOCALAPPDATA'] ?? '';
      return [
        'yt-dlp.exe',
        'yt-dlp',
        if (localAppData.isNotEmpty)
          p.join(localAppData, 'Microsoft', 'WinGet', 'Links', 'yt-dlp.exe'),
        if (userProfile.isNotEmpty)
          p.join(userProfile, 'scoop', 'shims', 'yt-dlp.exe'),
        if (userProfile.isNotEmpty)
          p.join(userProfile, 'AppData', 'Local', 'Programs', 'yt-dlp', 'yt-dlp.exe'),
        r'C:\ProgramData\chocolatey\bin\yt-dlp.exe',
      ];
    }
    return [
      'yt-dlp',
      '/usr/local/bin/yt-dlp',
      '/usr/bin/yt-dlp',
      '/opt/homebrew/bin/yt-dlp',
    ];
  }

  Future<String?> _findExecutable() async {
    if (_resolvedExecutable != null) return _resolvedExecutable;
    for (final candidate in _candidatePaths) {
      try {
        final result = await Process.run(
          candidate,
          ['--version'],
          runInShell: Platform.isWindows,
        ).timeout(const Duration(seconds: 5));
        if (result.exitCode == 0) {
          _resolvedExecutable = candidate;
          return candidate;
        }
      } on Object {
        // Candidate not found or not executable, continue searching.
      }
    }
    return null;
  }

  @override
  Future<bool> isAvailable() async {
    return (await _findExecutable()) != null;
  }

  @override
  Future<YtDlpResult> run(
    List<String> args, {
    String? workingDirectory,
    Duration? timeout,
  }) async {
    final exe = await _findExecutable();
    if (exe == null) {
      return const YtDlpResult(
        exitCode: -1,
        stdout: '',
        stderr: 'yt-dlp is not installed or not found on PATH.',
      );
    }
    try {
      final processResult = await Process.run(
        exe,
        args,
        workingDirectory: workingDirectory,
        runInShell: Platform.isWindows,
      ).timeout(timeout ?? _defaultTimeout);

      return YtDlpResult(
        exitCode: processResult.exitCode,
        stdout: processResult.stdout?.toString() ?? '',
        stderr: processResult.stderr?.toString() ?? '',
      );
    } on TimeoutException {
      return const YtDlpResult(
        exitCode: -2,
        stdout: '',
        stderr: 'yt-dlp command timed out.',
      );
    } on Object catch (error) {
      return YtDlpResult(
        exitCode: -3,
        stdout: '',
        stderr: 'Failed to run yt-dlp: $error',
      );
    }
  }
}

/// Runner using MethodChannel for Android in-process yt-dlp execution.
class AndroidMethodChannelYtDlpRunner implements YtDlpRunner {
  static const _channel = MethodChannel('revolvix/yt_dlp');

  /// Cached result of a successful engine initialization. Native init is
  /// idempotent, so success is cached; failures are not, so the next call
  /// retries (native init also warms up eagerly at app startup).
  static bool? _available;

  @override
  Future<bool> isAvailable() async {
    final cached = _available;
    if (cached != null) return cached;
    try {
      await _channel.invokeMethod('init');
      _available = true;
      return true;
    } on PlatformException {
      return false;
    }
  }

  @override
  Future<YtDlpResult> run(
    List<String> args, {
    String? workingDirectory,
    Duration? timeout,
  }) async {
    if (!await isAvailable()) {
      return const YtDlpResult(
        exitCode: -1,
        stdout: '',
        stderr: 'The bundled YouTube engine failed to initialize.',
      );
    }
    try {
      final Map<dynamic, dynamic> result = await _channel.invokeMethod('execute', {
        'args': args,
        'workingDirectory': workingDirectory,
        'timeoutMs': timeout?.inMilliseconds ?? 45000,
      });
      return YtDlpResult(
        exitCode: result['exitCode'] as int,
        stdout: result['stdout'] as String,
        stderr: result['stderr'] as String,
      );
    } on PlatformException catch (e) {
      return YtDlpResult(
        exitCode: -3,
        stdout: '',
        stderr: e.message ?? 'Unknown platform error',
      );
    }
  }
}

YtDlpRunner defaultYtDlpRunner() {
  if (Platform.isAndroid) return AndroidMethodChannelYtDlpRunner();
  return ProcessYtDlpRunner();
}

/// YouTube metadata search, direct streaming resolution, and audio download
/// powered by yt-dlp at the platform boundary.
class YouTubeProvider
    implements MetadataSearchProvider, PlaybackResolver, MediaDownloader {
  YouTubeProvider({YtDlpRunner? runner})
      : _runner = runner ?? defaultYtDlpRunner();


  final YtDlpRunner _runner;

  @override
  ProviderSource get source => ProviderSource.youtube;

  @override
  Future<SearchResults> search(String query, {int limit = 15}) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) {
      return SearchResults(source: source, items: const []);
    }

    final available = await _runner.isAvailable();
    if (!available) {
      return SearchResults(
        source: source,
        items: const [],
        error: Platform.isAndroid
            ? 'The bundled YouTube engine failed to initialize.'
            : 'yt-dlp is not installed. Install yt-dlp to search and play YouTube audio.',
      );
    }

    final searchCount = limit.clamp(1, 25);
    final result = await _runner.run([
      'ytsearch$searchCount:$trimmed',
      '--dump-json',
      '--flat-playlist',
      '--no-playlist',
      '--no-warnings',
      '--ignore-errors',
    ], timeout: const Duration(seconds: 20));

    if (!result.isSuccess && result.stdout.trim().isEmpty) {
      return SearchResults(
        source: source,
        items: const [],
        error: 'YouTube search failed: ${result.stderr.trim()}',
      );
    }

    final items = <CatalogItem>[];
    final lines = const LineSplitter().convert(result.stdout);
    for (final line in lines) {
      final trimmedLine = line.trim();
      if (trimmedLine.isEmpty) continue;
      try {
        final data = jsonDecode(trimmedLine);
        if (data is! Map<String, dynamic>) continue;

        final id = data['id']?.toString();
        final title = data['title']?.toString().trim() ?? '';
        if (id == null || id.isEmpty || title.isEmpty) continue;

        // Flatten uploader / channel into artist
        final artist = (data['uploader'] ??
                data['channel'] ??
                data['artist'] ??
                '')
            .toString()
            .trim();

        // Extract duration
        final durationSec = (data['duration'] is num)
            ? (data['duration'] as num).toInt()
            : null;
        final duration = durationSec != null && durationSec > 0
            ? Duration(seconds: durationSec)
            : null;

        // Extract thumbnail
        String? artworkUrl = data['thumbnail']?.toString();
        if (artworkUrl == null || artworkUrl.isEmpty) {
          final thumbs = data['thumbnails'];
          if (thumbs is List && thumbs.isNotEmpty) {
            final last = thumbs.last;
            if (last is Map && last['url'] != null) {
              artworkUrl = last['url'].toString();
            }
          }
        }
        if (artworkUrl == null || artworkUrl.isEmpty) {
          artworkUrl = 'https://i.ytimg.com/vi/$id/hqdefault.jpg';
        }

        items.add(
          CatalogItem(
            source: source,
            externalId: id,
            title: title,
            artist: artist,
            duration: duration,
            artworkUrl: artworkUrl,
            variant: detectVariant(title),
            streamable: true,
            downloadable: true,
            qualityLabel: 'Audio',
            fileExtension: 'm4a',
            attributionLabel: 'YouTube',
            externalUrl: Uri.parse('https://www.youtube.com/watch?v=$id'),
          ),
        );
      } on Object {
        // Skip malformed JSON line
      }
    }

    return SearchResults(
      source: source,
      items: items,
      attribution: 'YouTube audio via yt-dlp',
    );
  }

  @override
  Future<ResolvedPlayback> resolvePlayback(CatalogItem item) async {
    if (Platform.isAndroid) {
      try {
        const channel = MethodChannel('revolvix/youtube_resolver');
        final Map<dynamic, dynamic>? res = await channel.invokeMethod('resolve', {
          'videoId': item.externalId,
        });
        if (res != null && res['url'] != null) {
          final url = res['url'] as String;
          final userAgent = res['userAgent'] as String? ?? '';
          return ResolvedPlayback(
            uri: Uri.parse(url),
            headers: userAgent.isNotEmpty ? {'User-Agent': userAgent} : const {},
          );
        }
      } on Object catch (e) {
        debugPrint('Android InnerTube VISIONOS resolve failed: $e');
      }
    }

    // Fallback or Desktop: use existing yt-dlp staging method
    final videoUrl = 'https://www.youtube.com/watch?v=${item.externalId}';
    final stage = await Directory.systemTemp.createTemp('revolvix-stream-');
    try {
      final outputTemplate = p.join(stage.path, '%(id)s.%(ext)s');
      final result = await _runner.run([
        '-f',
        'bestaudio/best',
        '--extract-audio',
        '--audio-format',
        'm4a',
        '--audio-quality',
        '5',
        '-o',
        outputTemplate,
        '--no-warnings',
        videoUrl,
      ], workingDirectory: stage.path, timeout: const Duration(seconds: 45));

      if (!result.isSuccess) {
        await stage.delete(recursive: true);
        if (RegExp(r'\b403\b').hasMatch(result.stderr)) {
          return const ResolvedPlayback(
            accessDenied: true,
            unavailableReason: 'YouTube declined playback for this recording.',
          );
        }
        return const ResolvedPlayback(
          unavailableReason: 'YouTube playback is unavailable. Try again later.',
        );
      }

      final files = stage
          .listSync()
          .whereType<File>()
          .where((f) {
            final ext = p.extension(f.path).toLowerCase().replaceFirst('.', '');
            return LocalLibrary.extensions.contains(ext);
          })
          .toList();

      if (files.isEmpty) {
        return const ResolvedPlayback(
          unavailableReason: 'No streamable audio file could be prepared.',
        );
      }

      return ResolvedPlayback(uri: files.first.uri);
    } on Object catch (e) {
      return ResolvedPlayback(
        unavailableReason: 'Failed to prepare stream: $e',
      );
    }
  }

  @override
  Future<ImportResult> downloadToLibrary(
    CatalogItem item,
    LocalLibrary library,
  ) async {
    final videoUrl = 'https://www.youtube.com/watch?v=${item.externalId}';
    final stage = await Directory.systemTemp.createTemp('revolvix-yt-');
    try {
      final outputTemplate = p.join(stage.path, '%(title)s.%(ext)s');
      final result = await _runner.run([
        '-x',
        '--audio-format',
        'm4a',
        '--audio-quality',
        '0',
        '--embed-thumbnail',
        '--add-metadata',
        '-o',
        outputTemplate,
        '--no-warnings',
        videoUrl,
      ], workingDirectory: stage.path, timeout: const Duration(minutes: 4));

      if (!result.isSuccess) {
        throw FormatException(
          'yt-dlp download failed: ${result.stderr.trim()}',
        );
      }

      final files = stage
          .listSync()
          .whereType<File>()
          .where((f) {
            final ext = p.extension(f.path).toLowerCase().replaceFirst('.', '');
            return LocalLibrary.extensions.contains(ext);
          })
          .toList();

      if (files.isEmpty) {
        throw const FormatException('No downloaded audio file found.');
      }

      final downloadedFile = files.first;
      final fileName = p.basename(downloadedFile.path);
      return await library.importFiles([
        XFile(downloadedFile.path, name: fileName),
      ]);
    } finally {
      try {
        await stage.delete(recursive: true);
      } on Object catch (e) {
        debugPrint('Failed to clean up YouTube staging dir: $e');
      }
    }
  }

  void close() {
    // No persistent network sockets held directly by provider
  }
}
