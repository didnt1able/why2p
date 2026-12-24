import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'package:http/http.dart' as http;

import 'http_client_factory.dart';
import 'models.dart';

class AuthStatus {
  const AuthStatus({
    required this.authRequired,
    required this.authenticated,
    required this.webMode,
    this.needsSetup = false,
  });

  final bool authRequired;
  final bool authenticated;
  final bool webMode;
  final bool needsSetup;

  factory AuthStatus.fromJson(Map<String, dynamic> json) => AuthStatus(
    authRequired: json['authRequired'] == true,
    authenticated: json['authenticated'] == true,
    webMode: json['webMode'] == true,
    needsSetup: json['needsSetup'] == true,
  );
}

class ApiClient {
  ApiClient({
    required this.baseUrl,
    required this.token,
    http.Client? client,
    this.onUnauthorized,
  }) : _client = client ?? createHttpClient();

  final String baseUrl;
  final String token;
  final http.Client _client;
  final VoidCallback? onUnauthorized;

  Map<String, String> get _headers => {
    if (token.isNotEmpty) 'Authorization': 'Bearer $token',
    'Content-Type': 'application/json',
  };

  void close() => _client.close();

  Future<AuthStatus> authStatus() async {
    final json = await _get('/v1/auth/status');
    return AuthStatus.fromJson(json);
  }

  Future<void> login(String password) async {
    await _sendJson('POST', '/v1/auth/login', {'password': password});
  }

  Future<void> setupPassword(String password) async {
    await _sendJson('POST', '/v1/auth/setup', {'password': password});
  }

  Future<void> logout() async {
    await _sendJson('POST', '/v1/auth/logout', {});
  }

  Future<StatusSnapshot> status() async {
    final json = await _get('/v1/status');
    return StatusSnapshot.fromJson(json);
  }

  Future<MetricsSnapshot> metrics() async {
    final json = await _get('/v1/metrics');
    return MetricsSnapshot.fromJson(json);
  }

  Future<PeerQualitySnapshot> peerQuality({int limit = 500}) async {
    final json = await _get('/v1/metrics/peers?limit=$limit');
    return PeerQualitySnapshot.fromJson(json);
  }

  Future<int> clearStalePeerProfiles() async {
    final json = await _sendJson('POST', '/v1/metrics/peers/clear-stale', {});
    final removed = json['removed'];
    if (removed is int) return removed;
    return int.tryParse('$removed') ?? 0;
  }

  Future<void> start() => _post('/v1/router/start');
  Future<void> stop() => _post('/v1/router/stop');
  Future<void> restart() => _post('/v1/router/restart');
  Future<void> graceful() => _post('/v1/router/shutdown-graceful');
  Future<void> reseed() => _post('/v1/router/reseed');

  Future<List<HostInterface>> interfaces() async {
    final json = await _get('/v1/interfaces');
    return (json['interfaces'] as List? ?? [])
        .whereType<Map>()
        .map((e) => HostInterface.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  Future<AppRouterConfig> getConfig() async =>
      AppRouterConfig.fromJson(await _get('/v1/config'));

  Future<AppRouterConfig> putConfig(AppRouterConfig cfg) async {
    final json = await _sendJson('PUT', '/v1/config', cfg.toJson());
    return AppRouterConfig.fromJson(json);
  }

  Future<void> applyInterface({
    required String ifname,
    String ifname4 = '',
    String ifname6 = '',
    String address4 = '',
    String address6 = '',
  }) async {
    await _send('POST', '/v1/config/interface', {
      'ifname': ifname,
      'ifname4': ifname4,
      'ifname6': ifname6,
      'address4': address4,
      'address6': address6,
    });
  }

  Future<List<TunnelEntry>> tunnels() async {
    final json = await _get('/v1/tunnels');
    return (json['tunnels'] as List? ?? [])
        .whereType<Map>()
        .map((e) => TunnelEntry.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  Future<void> addTunnel(TunnelEntry t) =>
      _send('POST', '/v1/tunnels', t.toJson());
  Future<void> updateTunnel(TunnelEntry t) =>
      _send('PUT', '/v1/tunnels', t.toJson());
  Future<void> deleteTunnel(String name) async {
    final uri = Uri.parse(
      '$baseUrl/v1/tunnels?name=${Uri.encodeQueryComponent(name)}',
    );
    final res = await _client.delete(uri, headers: _headers);
    _ensure(res);
  }

  Future<List<AddressEntry>> addressbook({String q = ''}) async {
    final json = await _get(
      '/v1/addressbook${q.isEmpty ? '' : '?q=${Uri.encodeQueryComponent(q)}'}',
    );
    return (json['entries'] as List? ?? [])
        .whereType<Map>()
        .map((e) => AddressEntry.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  Future<void> addHost(String host, String dest) =>
      _send('POST', '/v1/addressbook', {'host': host, 'destination': dest});

  Future<void> removeHost(String host) async {
    final uri = Uri.parse(
      '$baseUrl/v1/addressbook?host=${Uri.encodeQueryComponent(host)}',
    );
    final res = await _client.delete(uri, headers: _headers);
    _ensure(res);
  }

  Future<Map<String, dynamic>> subscriptions() =>
      _get('/v1/addressbook/subscriptions');

  Future<void> saveSubscriptions(String defaultUrl, List<String> subs) => _send(
    'PUT',
    '/v1/addressbook/subscriptions',
    {'defaulturl': defaultUrl, 'subscriptions': subs},
  );

  Future<List<LogLine>> logs({String level = '', String q = ''}) async {
    final json = await _get(
      '/v1/logs?limit=800&level=$level&q=${Uri.encodeQueryComponent(q)}',
    );
    return (json['lines'] as List? ?? [])
        .whereType<Map>()
        .map((e) => LogLine.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  Future<void> clearLogs() => _post('/v1/logs/clear');

  Future<String> exportLogs() async {
    final res = await _client.get(
      Uri.parse('$baseUrl/v1/logs/export'),
      headers: _headers,
    );
    _ensure(res);
    return res.body;
  }

  Future<String> rawConfig() async =>
      '${(await _get('/v1/config/raw'))['text'] ?? ''}';
  Future<String> rawTunnels() async =>
      '${(await _get('/v1/tunnels/raw'))['text'] ?? ''}';

  Future<void> saveRawConfig(String text) =>
      _send('PUT', '/v1/config/raw', {'text': text, 'restart': true});
  Future<void> saveRawTunnels(String text) =>
      _send('PUT', '/v1/tunnels/raw', {'text': text, 'restart': true});

  Future<List<BrowserInfo>> browsers() async {
    final json = await _get('/v1/browsers');
    return (json['browsers'] as List? ?? [])
        .whereType<Map>()
        .map((e) => BrowserInfo.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  Future<List<CustomBrowser>> customBrowsers() async {
    final json = await _get('/v1/browsers');
    final raw = json['custom'] as List? ?? [];
    return raw
        .whereType<Map>()
        .map((e) => CustomBrowser.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  Future<void> saveCustomBrowser(CustomBrowser browser) =>
      _send('PUT', '/v1/browsers/custom', browser.toJson());

  Future<void> removeCustomBrowser(String id) => _send(
    'DELETE',
    '/v1/browsers/custom?id=${Uri.encodeQueryComponent(id)}',
    {'id': id},
  );

  Future<void> launchBrowser({
    String browserId = '',
    String url = '',
    bool ephemeral = false,
  }) => _send('POST', '/v1/browser/launch', {
    'browserId': browserId,
    'url': url,
    'ephemeral': ephemeral,
  });

  Future<Map<String, dynamic>> proxyHealth() => _get('/v1/proxy/health');

  Future<void> openDir(String which) =>
      _send('POST', '/v1/open-dir', {'which': which});

  Future<List<DestKey>> keys() async {
    final json = await _get('/v1/keys');
    return (json['keys'] as List? ?? [])
        .whereType<Map>()
        .map((e) => DestKey.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  Future<DestKey> generateKey(String name) async {
    final json = await _sendJson('POST', '/v1/keys', {'name': name});
    return DestKey.fromJson(json);
  }

  Future<DestKey> importKey(String path, {String name = ''}) async {
    final json = await _sendJson('POST', '/v1/keys/import', {
      'path': path,
      'name': name,
    });
    return DestKey.fromJson(json);
  }

  Future<void> deleteKey(String name) async {
    final uri = Uri.parse(
      '$baseUrl/v1/keys?name=${Uri.encodeQueryComponent(name)}',
    );
    final res = await _client.delete(uri, headers: _headers);
    _ensure(res);
  }

  Future<List<Eepsite>> eepsites() async {
    final json = await _get('/v1/eepsites');
    return (json['sites'] as List? ?? [])
        .whereType<Map>()
        .map((e) => Eepsite.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  Future<Eepsite> createEepsite(Map<String, dynamic> body) async {
    final json = await _sendJson('POST', '/v1/eepsites', body);
    return Eepsite.fromJson(json);
  }

  Future<Eepsite> updateEepsite(Map<String, dynamic> body) async {
    final json = await _sendJson('PUT', '/v1/eepsites', body);
    return Eepsite.fromJson(json);
  }

  Future<void> startEepsite(String id) =>
      _post('/v1/eepsites/start?id=${Uri.encodeQueryComponent(id)}');
  Future<void> stopEepsite(String id) =>
      _post('/v1/eepsites/stop?id=${Uri.encodeQueryComponent(id)}');

  Future<void> deleteEepsite(String id) async {
    final uri = Uri.parse(
      '$baseUrl/v1/eepsites?id=${Uri.encodeQueryComponent(id)}',
    );
    final res = await _client.delete(uri, headers: _headers);
    _ensure(res);
  }

  Future<List<String>> eepsiteFiles(String id) async {
    final json = await _get(
      '/v1/eepsites/files?id=${Uri.encodeQueryComponent(id)}&list=1',
    );
    return (json['files'] as List? ?? []).map((e) => '$e').toList();
  }

  Future<String> readEepsiteFile(String id, String path) async {
    final json = await _get(
      '/v1/eepsites/files?id=${Uri.encodeQueryComponent(id)}&path=${Uri.encodeQueryComponent(path)}',
    );
    return '${json['text'] ?? ''}';
  }

  Future<void> writeEepsiteFile(String id, String path, String text) => _send(
    'PUT',
    '/v1/eepsites/files',
    {'id': id, 'path': path, 'text': text},
  );

  Future<void> openEepsiteFolder(String id) =>
      _send('POST', '/v1/eepsites/open', {'id': id});

  Future<Map<String, dynamic>> eepsiteLive({String id = ''}) => _get(
    '/v1/eepsites/live${id.isEmpty ? '' : '?id=${Uri.encodeQueryComponent(id)}'}',
  );

  Future<Map<String, dynamic>> eepsiteHealth(String id) =>
      _get('/v1/eepsites/health?id=${Uri.encodeQueryComponent(id)}');

  Future<void> rebuildEepsite(String id) =>
      _post('/v1/eepsites/rebuild?id=${Uri.encodeQueryComponent(id)}');

  Future<Map<String, dynamic>> deployEepsitePaths(
    String id,
    List<String> paths, {
    String dest = '',
  }) => _sendJson(
    'POST',
    '/v1/eepsites/deploy?id=${Uri.encodeQueryComponent(id)}',
    {'id': id, 'paths': paths, 'path': dest},
  );

  Future<Map<String, dynamic>> eepsiteVanity(
    String id, {
    String host = '',
  }) => _get(
    '/v1/eepsites/vanity?id=${Uri.encodeQueryComponent(id)}&host=${Uri.encodeQueryComponent(host)}',
  );

  Future<void> clearEepsiteLogs(String id) =>
      _post('/v1/eepsites/logs/clear?id=${Uri.encodeQueryComponent(id)}');

  Future<DestKey> backupKey(String name, String path) async {
    final json = await _sendJson('POST', '/v1/keys/backup', {
      'name': name,
      'path': path,
    });
    return DestKey.fromJson(json);
  }

  Future<List<DirectorySite>> directory() async {
    final json = await _get('/v1/directory');
    return (json['sites'] as List? ?? [])
        .whereType<Map>()
        .map((e) => DirectorySite.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  Future<List<Map<String, dynamic>>> tunnelPresets() async {
    final json = await _get('/v1/presets/tunnels');
    return (json['presets'] as List? ?? [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
  }

  Future<String> applyTunnelPreset(String id) async {
    final json = await _sendJson('POST', '/v1/presets/tunnels', {'id': id});
    return '${json['message'] ?? 'Applied'}';
  }

  Future<String> applyTunnelState(TunnelEntry t) async {
    final json = await _sendJson('PUT', '/v1/tunnels', t.toJson());
    final msg = '${json['message'] ?? ''}';
    if (msg.isNotEmpty) return msg;
    return t.enabled ? 'Enabled ${t.name}' : 'Disabled ${t.name}';
  }

  Future<List<Map<String, dynamic>>> perfPresets() async {
    final json = await _get('/v1/presets/performance');
    return (json['presets'] as List? ?? [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
  }

  Future<Map<String, dynamic>> applyPerfPreset(String id) async {
    return _sendJson('POST', '/v1/presets/performance', {'id': id});
  }

  Future<Map<String, dynamic>> diagnostics({String ifname = ''}) => _get(
    '/v1/network/diagnostics${ifname.isEmpty ? '' : '?ifname=${Uri.encodeQueryComponent(ifname)}'}',
  );

  Future<UpdateStatus> checkUpdate() async =>
      UpdateStatus.fromJson(await _get('/v1/update/check'));

  Future<UpdateStatus> updateStatus() async =>
      UpdateStatus.fromJson(await _get('/v1/update/status'));

  Future<UpdateStatus> installUpdate() async {
    final json = await _sendJson('POST', '/v1/update/install', {});
    if (json['status'] is Map) {
      return UpdateStatus.fromJson(
        Map<String, dynamic>.from(json['status'] as Map),
      );
    }
    return UpdateStatus.fromJson(json);
  }

  Future<UpdateStatus> restartAfterUpdate() async {
    final json = await _sendJson('POST', '/v1/update/restart', {});
    if (json['status'] is Map) {
      return UpdateStatus.fromJson(
        Map<String, dynamic>.from(json['status'] as Map),
      );
    }
    return UpdateStatus.fromJson(json);
  }

  Future<Map<String, dynamic>> desktopSettingsPayload() =>
      _get('/v1/desktop/settings');

  Future<DesktopSettings> desktopSettings() async {
    final json = await desktopSettingsPayload();
    return DesktopSettings.fromJson(
      Map<String, dynamic>.from(json['settings'] as Map? ?? {}),
    );
  }

  Future<void> saveDesktopSettings(DesktopSettings settings) =>
      _send('PUT', '/v1/desktop/settings', settings.toJson());

  Future<Map<String, dynamic>> desktopEvents({bool wait = false}) => _get(
    '/v1/desktop/events${wait ? '?wait=1' : ''}',
    timeout: wait ? _desktopEventsWaitTimeout : _timeout,
  );

  Future<Map<String, dynamic>> torrents() => _get('/api/torrents');

  Future<Map<String, dynamic>> torrentMagnet(String id) =>
      _get('/api/torrents/magnet?id=${Uri.encodeQueryComponent(id)}');

  Future<Map<String, dynamic>> exportTorrent(String id, String path) =>
      _sendJson('POST', '/api/torrents/export', {'id': id, 'path': path});

  Future<Map<String, dynamic>> pickTorrentPath({
    String kind = 'file',
    String name = '',
  }) {
    final query = StringBuffer(
      '/api/torrents/pick?kind=${Uri.encodeQueryComponent(kind)}',
    );
    if (name.isNotEmpty) {
      query.write('&name=${Uri.encodeQueryComponent(name)}');
    }
    return _sendJson('POST', query.toString(), {}, timeout: null);
  }

  Future<Map<String, dynamic>> torrentClients() =>
      _get('/api/torrents/clients');

  Future<Map<String, dynamic>> addMagnet(String magnet) =>
      _sendJson('POST', '/api/torrents/add', {'magnet': magnet});

  Future<Map<String, dynamic>> addTorrentPath(String path) =>
      _sendJson('POST', '/api/torrents/add', {'path': path});

  Future<Map<String, dynamic>> addTorrentBytes(
    List<int> bytes, {
    String name = 'upload.torrent',
  }) async {
    final req = http.MultipartRequest(
      'POST',
      Uri.parse('$baseUrl/api/torrents/add'),
    );
    if (token.isNotEmpty) {
      req.headers['Authorization'] = 'Bearer $token';
    }
    req.files.add(
      http.MultipartFile.fromBytes('torrent', bytes, filename: name),
    );
    final streamed = await _withTimeout(_client.send(req), _timeout);
    final res = await _withTimeout(
      http.Response.fromStream(streamed),
      _timeout,
    );
    _ensure(res);
    if (res.body.isEmpty) return {};
    return jsonDecode(res.body) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> createTorrent(Map<String, dynamic> body) =>
      _sendJson('POST', '/api/torrents/create', body);

  Future<void> torrentPause(String id) =>
      _post('/api/torrents/pause?id=${Uri.encodeQueryComponent(id)}');

  Future<void> torrentResume(String id) =>
      _post('/api/torrents/resume?id=${Uri.encodeQueryComponent(id)}');

  Future<void> torrentRemove(String id, {bool deleteFiles = false}) => _post(
    '/api/torrents/remove?id=${Uri.encodeQueryComponent(id)}&deleteFiles=${deleteFiles ? 'true' : 'false'}',
  );

  Future<void> setTorrentFolder(String path) =>
      _send('POST', '/api/torrents/folder', {'path': path});

  Future<void> openTorrent(String id) =>
      _post('/api/torrents/open?id=${Uri.encodeQueryComponent(id)}');

  Future<Map<String, dynamic>> enableSam() =>
      _sendJson('POST', '/api/torrents/sam/enable', {});

  Future<void> applyQBittorrent() =>
      _post('/api/torrents/clients/qbittorrent/apply');

  Future<void> launchTorrentClient(String id) =>
      _send('POST', '/api/torrents/clients/launch', {'id': id});

  Future<Map<String, dynamic>> torrentDetail(String id) =>
      _get('/api/torrents/detail?id=${Uri.encodeQueryComponent(id)}');

  Future<Map<String, dynamic>> torrentFiles(String id) =>
      _get('/api/torrents/files?id=${Uri.encodeQueryComponent(id)}');

  Future<Map<String, dynamic>> setTorrentFilePriority(
    String id,
    int index,
    String priority,
  ) => _sendJson('POST', '/api/torrents/files', {
    'id': id,
    'index': index,
    'priority': priority,
  });

  Future<Map<String, dynamic>> torrentPeers(String id) =>
      _get('/api/torrents/peers?id=${Uri.encodeQueryComponent(id)}');

  Future<Map<String, dynamic>> torrentTrackers(String id) =>
      _get('/api/torrents/trackers?id=${Uri.encodeQueryComponent(id)}');

  Future<Map<String, dynamic>> addTorrentTracker(String id, String url) =>
      _sendJson('POST', '/api/torrents/trackers', {'id': id, 'url': url});

  Future<Map<String, dynamic>> removeTorrentTracker(String id, String url) =>
      _sendJson('POST', '/api/torrents/trackers/remove', {
        'id': id,
        'url': url,
      });

  Future<void> torrentRecheck(String id) =>
      _post('/api/torrents/recheck?id=${Uri.encodeQueryComponent(id)}');

  Future<void> torrentReannounce(String id) =>
      _post('/api/torrents/reannounce?id=${Uri.encodeQueryComponent(id)}');

  Future<Map<String, dynamic>> torrentLimits() => _get('/api/torrents/limits');

  Future<Map<String, dynamic>> setTorrentLimits(Map<String, dynamic> body) =>
      _sendJson('POST', '/api/torrents/limits', body);

  Future<void> setTorrentCategory(
    String id,
    String category, {
    List<String> tags = const [],
  }) => _send('POST', '/api/torrents/category', {
    'id': id,
    'category': category,
    'tags': tags,
  });

  Future<Map<String, dynamic>> natpmpStatus() => _get('/v1/network/natpmp');

  Future<Map<String, dynamic>> syncNatPMP(String gateway) =>
      _sendJson('POST', '/v1/network/natpmp', {'gateway': gateway});

  Future<Map<String, dynamic>> exportBackup(
    String passphrase, {
    String path = '',
  }) => _sendJson('POST', '/v1/backup/export', {
    'passphrase': passphrase,
    'path': path,
  });

  Future<void> restoreBackup(
    String passphrase, {
    String path = '',
    String archive = '',
  }) => _send('POST', '/v1/backup/restore', {
    'passphrase': passphrase,
    'path': path,
    'archive': archive,
  });

  Future<Map<String, dynamic>> eepsiteTree(String id) =>
      _get('/v1/eepsites/studio?id=${Uri.encodeQueryComponent(id)}');

  Future<Map<String, dynamic>> eepsiteStats(String id) =>
      _get('/v1/eepsites/studio?id=${Uri.encodeQueryComponent(id)}&view=stats');

  Future<void> studioAction(Map<String, dynamic> body) =>
      _send('POST', '/v1/eepsites/studio', body);

  Future<Map<String, dynamic>> domainHelper({
    String host = '',
    String destination = '',
    String key = '',
  }) => _get(
    '/v1/domain-helper?host=${Uri.encodeQueryComponent(host)}&destination=${Uri.encodeQueryComponent(destination)}&key=${Uri.encodeQueryComponent(key)}',
  );

  static const _timeout = Duration(seconds: 20);
  static const _desktopEventsWaitTimeout = Duration(seconds: 35);

  Future<T> _withTimeout<T>(Future<T> future, Duration? timeout) async {
    if (timeout == null) return future;
    final expired = Completer<void>();
    final timer = Timer(timeout, () {
      if (!expired.isCompleted) expired.complete();
    });
    try {
      return await Future.any<T>([
        future,
        expired.future.then((_) {
          throw TimeoutException('API request timed out', timeout);
        }),
      ]);
    } finally {
      timer.cancel();
    }
  }

  Future<Map<String, dynamic>> _get(
    String path, {
    Duration? timeout = _timeout,
  }) async {
    final res = await _withTimeout(
      _client.get(Uri.parse('$baseUrl$path'), headers: _headers),
      timeout,
    );
    _ensure(res);
    return jsonDecode(res.body) as Map<String, dynamic>;
  }

  Future<void> _post(String path) async {
    final res = await _withTimeout(
      _client.post(Uri.parse('$baseUrl$path'), headers: _headers),
      _timeout,
    );
    _ensure(res);
  }

  Future<void> _send(
    String method,
    String path,
    Map<String, dynamic> body,
  ) async {
    await _sendJson(method, path, body);
  }

  Future<Map<String, dynamic>> _sendJson(
    String method,
    String path,
    Map<String, dynamic> body, {
    Duration? timeout = _timeout,
  }) async {
    final req = http.Request(method, Uri.parse('$baseUrl$path'))
      ..headers.addAll(_headers)
      ..body = jsonEncode(body);
    final streamed = await _withTimeout(_client.send(req), timeout);
    final res = await _withTimeout(http.Response.fromStream(streamed), timeout);
    _ensure(res);
    if (res.body.isEmpty) return {};
    return jsonDecode(res.body) as Map<String, dynamic>;
  }

  void _ensure(http.Response res) {
    if (res.statusCode == 401) {
      onUnauthorized?.call();
    }
    if (res.statusCode >= 300) {
      throw Exception('API ${res.statusCode}: ${res.body}');
    }
  }
}
