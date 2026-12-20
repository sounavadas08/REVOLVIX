import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import 'sync_models.dart';

class CloudConfiguration {
  const CloudConfiguration._(this.origin, this.publishableKey);

  final Uri origin;
  final String publishableKey;

  static CloudConfiguration? fromBuild() => parse(
    const String.fromEnvironment('SUPABASE_URL'),
    const String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY'),
  );

  static CloudConfiguration? parse(String url, String key) {
    if (url.isEmpty && key.isEmpty) return null;
    final uri = Uri.tryParse(url);
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment ||
        (uri.path.isNotEmpty && uri.path != '/') ||
        !RegExp(r'^sb_publishable_[A-Za-z0-9_-]+$').hasMatch(key)) {
      throw const FormatException(
        'Provide an HTTPS Supabase project origin and its publishable key.',
      );
    }
    return CloudConfiguration._(uri.replace(path: ''), key);
  }

  String get namespace =>
      sha256.convert(utf8.encode(origin.toString())).toString();
}

class SupabaseSyncTransport implements SyncTransport {
  SupabaseSyncTransport(this.config, this._tokenFor, {HttpClient? client})
    : _client = client ?? HttpClient();

  final CloudConfiguration config;
  final String? Function(String owner) _tokenFor;
  final HttpClient _client;
  static const _timeout = Duration(seconds: 15);

  @override
  Future<void> register(String owner, String deviceId) async {
    final platform = Platform.isWindows ? 'windows' : 'android';
    await _rpc(owner, 'revolvix_sync_register_device', {
      'p_device_id': deviceId,
      'p_label': Platform.isWindows ? 'Windows' : 'Android',
      'p_platform': platform,
    });
  }

  @override
  Future<SyncPage> pull(String owner, String deviceId, int after) async {
    final result = await _rpc(owner, 'revolvix_sync_pull', {
      'p_device_id': deviceId,
      'p_after': after,
      'p_limit': 100,
    });
    try {
      return (
        cursor: result['cursor'] as int,
        hasMore: result['has_more'] as bool,
        changes: (result['changes'] as List)
            .map(
              (item) =>
                  SyncChange.fromJson(Map<String, Object?>.from(item as Map)),
            )
            .toList(),
      );
    } on TypeError {
      throw const SyncRequestException(configurationError: true);
    } on ArgumentError {
      throw const SyncRequestException(configurationError: true);
    }
  }

  @override
  Future<MutationResult> apply(SyncMutation mutation, String deviceId) async {
    final result = await _rpc(mutation.owner, 'revolvix_sync_apply', {
      'p_device_id': deviceId,
      'p_mutation_id': mutation.id,
      'p_kind': mutation.kind.name,
      'p_base_revision': mutation.baseRevision,
      'p_data': mutation.data,
    });
    final revision = result['revision'];
    if (result['status'] == 'applied' && revision is int && revision > 0) {
      return (applied: true, revision: revision);
    }
    if (result['status'] == 'conflict') return (applied: false, revision: null);
    throw const SyncRequestException(configurationError: true);
  }

  @override
  Future<List<CloudDevice>> devices(String owner) async {
    final body = await _request(
      owner,
      'GET',
      config.origin.replace(
        path: '/rest/v1/revolvix_devices',
        queryParameters: {
          'select': 'id,label,platform,revoked_at',
          'order': 'last_seen_at.desc,id',
          'limit': '100',
        },
      ),
    );
    if (body is! List) {
      throw const SyncRequestException(configurationError: true);
    }
    return body
        .map(
          (item) =>
              CloudDevice.fromJson(Map<String, Object?>.from(item as Map)),
        )
        .toList();
  }

  @override
  Future<void> revoke(
    String owner,
    String deviceId,
    String otherDeviceId,
  ) async {
    await _rpc(owner, 'revolvix_sync_revoke_device', {
      'p_device_id': deviceId,
      'p_target_id': otherDeviceId,
    });
  }

  Future<Map<String, Object?>> player(
    String owner,
    String device,
    String action,
    Map<String, Object?> data,
  ) => _rpc(owner, 'revolvix_player', {
    'p_device_id': device,
    'p_action': action,
    'p_data': data,
  });

  Future<Map<String, Object?>> _rpc(
    String owner,
    String function,
    Map<String, Object?> data,
  ) async {
    final body = await _request(
      owner,
      'POST',
      config.origin.replace(path: '/rest/v1/rpc/$function'),
      data,
    );
    if (body is! Map) {
      throw const SyncRequestException(configurationError: true);
    }
    return Map<String, Object?>.from(body);
  }

  Future<Object?> _request(
    String owner,
    String method,
    Uri uri, [
    Map<String, Object?>? data,
  ]) {
    final token = _tokenFor(owner);
    if (token == null) return Future.error(const SyncRequestException());
    // Capture the current account's bearer before awaiting any network I/O.
    return _send(method, uri, token, data).timeout(_timeout);
  }

  Future<Object?> _send(
    String method,
    Uri uri,
    String token,
    Map<String, Object?>? data,
  ) async {
    final request = await _client.openUrl(method, uri);
    request.followRedirects = false;
    request.headers.set('apikey', config.publishableKey);
    request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
    request.headers.set(HttpHeaders.acceptHeader, 'application/json');
    if (data != null) {
      request.headers.contentType = ContentType.json;
      request.write(jsonEncode(data));
    }
    final response = await request.close();
    final text = await response.transform(utf8.decoder).join();
    Object? body;
    try {
      body = text.isEmpty ? null : jsonDecode(text);
    } on FormatException {
      throw const SyncRequestException(configurationError: true);
    }
    if (response.statusCode >= 200 && response.statusCode < 300) return body;
    throw SyncRequestException(
      deviceUnavailable:
          response.statusCode == 403 &&
          body is Map &&
          body['message'] == 'revolvix_device_unavailable',
      configurationError:
          response.statusCode == 400 ||
          response.statusCode == 404 ||
          (response.statusCode >= 300 && response.statusCode < 400),
    );
  }

  void close() => _client.close(force: true);
}
