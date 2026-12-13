import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'app/library_shell.dart';
import 'design_system/liquid_glass.dart';
import 'features/library/local_library.dart';
import 'features/online/cloud_account.dart';
import 'features/online/cloud_transport.dart';
import 'features/playback/playback_controller.dart';
import 'features/providers/online_search_controller.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  if (Platform.isAndroid) {
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    SystemChrome.setSystemUIOverlayStyle(SystemUiOverlayStyle.light);
  }
  runApp(const RevolvixApp());
}

class RevolvixApp extends StatefulWidget {
  const RevolvixApp({super.key});

  @override
  State<RevolvixApp> createState() => _RevolvixAppState();
}

class _RevolvixAppState extends State<RevolvixApp> {
  Future<void>? _audioInit;
  LocalLibrary? _library;
  PlaybackController? _playback;
  CloudAccount? _account;
  OnlineSearchController? _search;
  StreamSubscription<ResumePoint>? _pauseMarkers;
  Future<({CloudAccount? account, bool failed})>? _online;
  late Future<LocalLibrary> _boot = _openLibrary();
  final Future<ui.FragmentProgram?> _program = _loadShader();
  late final AppLifecycleListener _lifecycle;

  static Future<ui.FragmentProgram?> _loadShader() async {
    try {
      return await ui.FragmentProgram.fromAsset('shaders/ambient.frag');
    } on Exception {
      return null;
    }
  }

  Future<LocalLibrary> _openLibrary() async {
    if (Platform.isAndroid) {
      try {
        await (_audioInit ??= JustAudioBackground.init(
          androidNotificationChannelId: 'com.revolvix.music.playback',
          androidNotificationChannelName: 'Music playback',
          androidNotificationOngoing: true,
        ));
      } on Exception {
        _audioInit = null;
        rethrow;
      }
    }
    final support = await getApplicationSupportDirectory();
    final library = await LocalLibrary.open(
      Directory(p.join(support.path, 'library')),
    );
    if (!mounted) {
      library.close();
      throw StateError('Application closed before the library opened.');
    }
    try {
      _playback = PlaybackController(library);
      _library = library;
      _search = OnlineSearchController();
      unawaited(_search!.loadSavedServer());
      _online = _openOnline(support);
      return library;
    } catch (_) {
      library.close();
      rethrow;
    }
  }

  Future<({CloudAccount? account, bool failed})> _openOnline(
    Directory root,
  ) async {
    try {
      final config = CloudConfiguration.fromBuild();
      if (config == null) return (account: null, failed: false);
      final account = await CloudAccount.open(config, root);
      if (!mounted) {
        account.dispose();
        return (account: null, failed: false);
      }
      _account = account;
      _pauseMarkers = _playback!.paused.listen(account.sync.saveResume);
      final state = WidgetsBinding.instance.lifecycleState;
      account.sync.setForeground(
        state == null || state == AppLifecycleState.resumed,
      );
      return (account: account, failed: false);
    } on Object {
      return (account: null, failed: true);
    }
  }

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onStateChange: (state) =>
          _account?.sync.setForeground(state == AppLifecycleState.resumed),
    );
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'REVOLVIX',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      brightness: Brightness.dark,
      colorScheme: const ColorScheme.dark(
        primary: accentColor,
        onPrimary: canvasColor,
        secondary: cyanColor,
        surface: Color(0xff151b29),
        onSurface: textColor,
      ),
      scaffoldBackgroundColor: canvasColor,
      visualDensity: VisualDensity.standard,
      sliderTheme: const SliderThemeData(trackHeight: 3),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: const Color(0xff171e30),
        contentTextStyle: const TextStyle(color: textColor),
        actionTextColor: accentColor,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: const Color(0xff171e30),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(19),
          borderSide: BorderSide.none,
        ),
      ),
    ),
    home: FutureBuilder<LocalLibrary>(
      future: _boot,
      builder: (context, snapshot) {
        if (snapshot.data case final library?) {
          return FutureBuilder<ui.FragmentProgram?>(
            future: _program,
            builder: (context, shader) => FutureBuilder(
              future: _online,
              builder: (context, online) => LibraryShell(
                library: library,
                playback: _playback!,
                program: shader.data,
                account: online.data?.account,
                accountConfigurationError: online.data?.failed ?? false,
                search: _search,
              ),
            ),
          );
        }
        return Scaffold(
          body: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const RevolvixMark(size: 88),
                const SizedBox(height: 20),
                const Text(
                  'REVOLVIX',
                  style: TextStyle(
                    letterSpacing: 6,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 26),
                if (snapshot.hasError) ...[
                  const Text('Could not open your music library.'),
                  TextButton(
                    onPressed: () => setState(() => _boot = _openLibrary()),
                    child: const Text('Retry'),
                  ),
                ] else
                  const CircularProgressIndicator.adaptive(
                    semanticsLabel: 'Opening your library',
                  ),
              ],
            ),
          ),
        );
      },
    ),
  );

  @override
  void dispose() {
    _lifecycle.dispose();
    unawaited(_pauseMarkers?.cancel());
    _search?.dispose();
    _account?.dispose();
    _playback?.dispose();
    _library?.close();
    super.dispose();
  }
}
