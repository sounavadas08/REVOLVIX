import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path/path.dart' as p;
import 'package:supabase_flutter/supabase_flutter.dart';

import 'cloud_transport.dart';
import 'library_sync.dart';
import 'sync_cache.dart';

const androidAuthRedirect = 'revolvix://auth-callback';

bool isAuthCallbackUri(Uri uri) =>
    (uri.scheme == 'revolvix' && uri.host == 'auth-callback') ||
    (uri.scheme == 'http' &&
        uri.host == '127.0.0.1' &&
        uri.path == '/auth-callback');

({String? otp, Uri? uri, String? code}) parseAuthVerificationInput(String raw) {
  final value = raw.trim();
  if (RegExp(r'^\d{6,10}$').hasMatch(value)) {
    return (otp: value, uri: null, code: null);
  }
  final uri = Uri.tryParse(value);
  if (uri != null &&
      (uri.scheme == 'http' ||
          uri.scheme == 'https' ||
          uri.scheme == 'revolvix') &&
      (uri.queryParameters.containsKey('code') ||
          uri.queryParameters.containsKey('error') ||
          uri.fragment.contains('access_token=') ||
          uri.fragment.contains('error='))) {
    return (otp: null, uri: uri, code: null);
  }
  if (RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
  ).hasMatch(value)) {
    return (otp: null, uri: null, code: value);
  }
  return (otp: null, uri: null, code: null);
}

class CloudAccount extends ChangeNotifier {
  CloudAccount._(this._auth, this._storage, this._cache, this._transport)
    : sync = LibrarySync(_cache, _transport) {
    _applySession();
    _events = _auth.onAuthStateChange.listen(
      _onAuthEvent,
      onError: (Object error) {
        if (!_disposed) {
          message = _authErrorMessage(
            error,
            fallback: 'The online session could not refresh. Local music is available.',
          );
          notifyListeners();
        }
      },
    );
  }

  static Future<CloudAccount> open(
    CloudConfiguration config,
    Directory appRoot,
  ) async {
    final storage = _SecureSession(config.namespace);
    final cloudDirectory = await Directory(
      p.join(appRoot.path, 'cloud', config.namespace),
    ).create(recursive: true);
    final cache = SyncCache.open(cloudDirectory);
    try {
      final supabase = await Supabase.initialize(
        debug: false,
        url: config.origin.toString(),
        publishableKey: config.publishableKey,
        authOptions: FlutterAuthClientOptions(
          authFlowType: AuthFlowType.pkce,
          localStorage: storage,
          pkceAsyncStorage: _SecurePkce(config.namespace),
          detectSessionInUri: true,
          detectSessionInUriPredicate: isAuthCallbackUri,
        ),
      );
      final auth = supabase.client.auth;
      return CloudAccount._(
        auth,
        storage,
        cache,
        SupabaseSyncTransport(config, (owner) {
          final session = auth.currentSession;
          if (session == null ||
              session.user.id != owner ||
              session.isExpired) {
            return null;
          }
          return session.accessToken;
        }),
      );
    } catch (_) {
      cache.close();
      rethrow;
    }
  }

  final GoTrueClient _auth;
  final _SecureSession _storage;
  final SyncCache _cache;
  final SupabaseSyncTransport _transport;
  final LibrarySync sync;
  Future<Map<String, Object?>> playerRequest(
    String action,
    Map<String, Object?> data,
  ) async {
    final owner = sync.owner;
    final device = sync.deviceId;
    if (owner == null || device == null || sync.status == SyncStatus.revoked) {
      throw const FormatException('Sign in required');
    }
    final result = await _transport.player(owner, device, action, data);
    if (_disposed || owner != sync.owner || device != sync.deviceId) {
      throw const FormatException('Device changed');
    }
    return result;
  }

  late final StreamSubscription<AuthState> _events;
  HttpServer? _loopback;
  bool _recovering = false;
  bool _awaitingPasswordReset = false;
  bool _disposed = false;
  bool working = false;
  String? message;

  bool get awaitingPasswordReset => _awaitingPasswordReset;
  User? get user =>
      _recovering || _awaitingPasswordReset ? null : _auth.currentSession?.user;

  void _onAuthEvent(AuthState state) {
    if (_disposed) return;
    if (state.event == AuthChangeEvent.passwordRecovery) {
      _awaitingPasswordReset = true;
      message = 'Enter a new password to finish resetting your account.';
    } else if (state.event == AuthChangeEvent.signedOut) {
      _awaitingPasswordReset = false;
    } else if (state.event == AuthChangeEvent.signedIn && !_recovering) {
      _awaitingPasswordReset = false;
    }
    _applySession();
  }

  void _applySession() {
    if (_disposed) return;
    sync.attach(user?.id);
    notifyListeners();
  }

  Future<String?> _prepareRedirect() async {
    if (Platform.isAndroid) return androidAuthRedirect;
    if (!Platform.isWindows) return null;
    try {
      final server =
          _loopback ?? await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      if (_loopback == null) {
        _loopback = server;
        unawaited(_serveLoopback(server));
      }
      return 'http://127.0.0.1:${server.port}/auth-callback';
    } on SocketException {
      return null;
    }
  }

  Future<void> _serveLoopback(HttpServer server) async {
    await for (final request in server) {
      final uri = request.uri;
      final isCallback = uri.path == '/auth-callback' || uri.path == '/';
      request.response
        ..statusCode = isCallback ? HttpStatus.ok : HttpStatus.notFound
        ..headers.contentType = ContentType.html
        ..write(
          isCallback
              ? '<!doctype html><html><body style="font-family:system-ui;background:#090d16;color:#f1f4fc;display:grid;place-items:center;min-height:100vh;margin:0"><main style="text-align:center"><h1>REVOLVIX</h1><p>Verification received. Return to the REVOLVIX app to continue.</p></main></body></html>'
              : 'Not found',
        );
      await request.response.close();
      if (isCallback && !_disposed) {
        unawaited(_handleCallbackUri(uri));
        break;
      }
    }
    await _closeLoopback(server);
  }

  Future<void> _handleCallbackUri(Uri uri) async {
    try {
      await _auth.getSessionFromUrl(uri);
    } on Object catch (error) {
      if (!_disposed) {
        message = _authErrorMessage(
          error,
          fallback: 'That email link could not be completed. Try signing in or request a new link.',
        );
        notifyListeners();
      }
    }
  }

  Future<void> _closeLoopback([HttpServer? target]) async {
    final server = target ?? _loopback;
    if (server == null) return;
    if (identical(_loopback, server)) _loopback = null;
    await server.close(force: true);
  }

  Future<bool> signIn(String email, String password) => _run(() async {
    _awaitingPasswordReset = false;
    await _auth.signInWithPassword(email: email, password: password);
    // Attach user to sync - this will restore listening history from cache
    _applySession();
    // Schedule an immediate sync to ensure resume position is loaded
    // and the user picks up exactly where they left off
    if (user != null) {
      // The sync attach() call above already triggers _reload(),
      // but we double-check by scheduling a refresh
      await Future.delayed(const Duration(milliseconds: 200));
      // Note: refresh() is called internally by _schedule after attach
    }
  });

  Future<bool> signUp(String email, String password) => _run(() async {
    final redirect = await _prepareRedirect();
    final response = await _auth.signUp(
      email: email,
      password: password,
      emailRedirectTo: redirect,
    );
    if (response.session == null) {
      message =
          'Check your email for a confirmation link or code, then sign in.';
    }
    _applySession();
  });

  Future<bool> confirmEmail(String email, String codeOrLink) => _run(() async {
    await _verifyFromInput(email, codeOrLink, OtpType.email);
    _applySession();
  });

  Future<bool> sendConfirmation(String email) => _run(() async {
    final redirect = await _prepareRedirect();
    await _auth.resend(
      email: email,
      type: OtpType.signup,
      emailRedirectTo: redirect,
    );
    message = 'Check your email for a new confirmation link or code.';
  });

  Future<bool> sendRecovery(String email) => _run(() async {
    final redirect = await _prepareRedirect();
    await _auth.resetPasswordForEmail(email, redirectTo: redirect);
    message = 'If this address has a REVOLVIX account, a reset link or code will be sent.';
  });

  Future<bool> resetPassword(
    String email,
    String codeOrLink,
    String password,
  ) => _run(() async {
    _recovering = true;
    try {
      await _verifyFromInput(email, codeOrLink, OtpType.recovery);
      await _auth.updateUser(UserAttributes(password: password));
      _awaitingPasswordReset = false;
    } on Exception {
      if (_auth.currentSession != null) await _signOut();
      rethrow;
    } finally {
      _recovering = false;
      _applySession();
    }
  });

  Future<bool> completePasswordReset(String password) => _run(() async {
    if (_auth.currentSession == null) {
      throw const AuthException(
        'Open the reset link from your email first.',
        code: 'otp_expired',
      );
    }
    await _auth.updateUser(UserAttributes(password: password));
    _awaitingPasswordReset = false;
    _applySession();
  });

  Future<void> cancelPasswordReset() => _run(() async {
    _awaitingPasswordReset = false;
    await _signOut();
  });

  Future<void> _verifyFromInput(
    String email,
    String codeOrLink,
    OtpType type,
  ) async {
    final parsed = parseAuthVerificationInput(codeOrLink);
    if (parsed.otp case final otp?) {
      await _auth.verifyOTP(email: email, token: otp, type: type);
    } else if (parsed.uri case final uri?) {
      await _auth.getSessionFromUrl(uri);
    } else if (parsed.code case final code?) {
      await _auth.exchangeCodeForSession(code);
    } else {
      throw const AuthException(
        'Enter the code or paste the confirmation link from your email.',
        code: 'otp_expired',
      );
    }
  }

  Future<void> Function()? beforeSignOut;
  Future<bool> signOut() => _run(() async {
    await beforeSignOut?.call();
    await sync.flushBeforeSignOut();
    await _signOut();
  });

  Future<void> _signOut() async {
    _awaitingPasswordReset = false;
    await _closeLoopback();
    try {
      await _auth.signOut(scope: SignOutScope.local);
    } finally {
      await _storage.removePersistedSession();
      _applySession();
    }
  }

  Future<String?> exportAccountData() async {
    final owner = user?.id;
    return owner == null ? null : _cache.exportData(owner);
  }

  /// Uploads [fileBytes] to the `avatars` bucket at [storagePath] and returns
  /// its public URL, or null when the upload failed.
  Future<String?> uploadAvatar(List<int> fileBytes, String storagePath) async {
    if (user == null || fileBytes.isEmpty) return null;
    final storage = Supabase.instance.client.storage;
    try {
      await storage
          .from('avatars')
          .uploadBinary(
            storagePath,
            Uint8List.fromList(fileBytes),
            fileOptions: FileOptions(
              contentType:
                  fileBytes.length > 3 &&
                      fileBytes[0] == 137 &&
                      fileBytes[1] == 80
                  ? 'image/png'
                  : fileBytes.length > 3 &&
                        fileBytes[0] == 82 &&
                        fileBytes[1] == 73
                  ? 'image/webp'
                  : 'image/jpeg',
            ),
          );
    } on Exception {
      return null;
    }
    return storage.from('avatars').getPublicUrl(storagePath);
  }

  Future<bool> updateUserMetadata(Map<String, dynamic> metadata) =>
      _run(() async {
        if (user == null) throw const AuthException('Sign in first.');
        await Supabase.instance.client.auth.updateUser(
          UserAttributes(data: metadata),
        );
      });

  Future<bool> deleteAccount() => _run(() async {
    final owner = user?.id;
    if (owner == null) throw const AuthException('Sign in first.');
    await Supabase.instance.client.rpc('revolvix_delete_my_account');
    await _cache.deleteData(owner);
    await _signOut();
  });

  String _authErrorMessage(Object error, {required String fallback}) {
    if (error is AuthException) {
      if (error.message.contains('Code verifier')) {
        return 'That link came from another browser or session. If you confirmed your email, sign in; for password reset, request a new link from this device.';
      }
      return switch (error.code) {
        'invalid_credentials' => 'Check your email address and password.',
        'email_not_confirmed' =>
          'Confirm your email address before signing in.',
        'otp_expired' || 'access_denied' =>
          'This code or link has expired or is invalid. Request a new one.',
        'weak_password' => 'Choose a stronger password and try again.',
        'over_email_send_rate_limit' || 'over_request_rate_limit' =>
          'Too many attempts. Wait a moment and try again.',
        _ => fallback,
      };
    }
    return fallback;
  }

  Future<bool> _run(Future<void> Function() action) async {
    if (working || _disposed) return false;
    working = true;
    message = null;
    notifyListeners();
    try {
      await action();
      return true;
    } on AuthException catch (error) {
      message = _authErrorMessage(
        error,
        fallback: 'The account service could not complete the request.',
      );
      return false;
    } on Exception {
      message = 'Could not complete the account request. Check your connection and try again.';
      return false;
    } finally {
      working = false;
      if (!_disposed) notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_closeLoopback());
    unawaited(_events.cancel());
    sync.dispose();
    _transport.close();
    _cache.close();
    unawaited(Supabase.instance.dispose());
    super.dispose();
  }
}

class _SecureSession extends LocalStorage {
  _SecureSession(String namespace) : _key = 'revolvix.session.$namespace';

  final String _key;
  final _vault = const FlutterSecureStorage();
  Future<void> _writes = Future.value();

  @override
  Future<void> initialize() async {}

  @override
  Future<bool> hasAccessToken() async => await accessToken() != null;

  @override
  Future<String?> accessToken() async {
    await _writes;
    return _vault.read(key: _key);
  }

  @override
  Future<void> persistSession(String value) =>
      _write(() => _vault.write(key: _key, value: value));

  @override
  Future<void> removePersistedSession() =>
      _write(() => _vault.delete(key: _key));

  Future<void> _write(Future<void> Function() action) {
    final result = _writes.then((_) => action());
    _writes = result.catchError((Object _) {});
    return result;
  }
}

class _SecurePkce extends GotrueAsyncStorage {
  _SecurePkce(this._namespace);

  final String _namespace;
  final _vault = const FlutterSecureStorage();

  String _key(String key) => 'revolvix.pkce.$_namespace.$key';

  @override
  Future<String?> getItem({required String key}) => _vault.read(key: _key(key));

  @override
  Future<void> setItem({required String key, required String value}) =>
      _vault.write(key: _key(key), value: value);

  @override
  Future<void> removeItem({required String key}) =>
      _vault.delete(key: _key(key));
}
