import 'dart:convert';

import 'package:http/http.dart' as http;

import 'models.dart';

class ApiClient {
  ApiClient({required this.baseUrl, required this.token});

  final String baseUrl;
  final String token;

  Map<String, String> get _headers => {
        'Authorization': 'Bearer $token',
        'Content-Type': 'application/json',
      };

  Future<StatusSnapshot> status() async {
    final json = await _get('/v1/status');
    return StatusSnapshot.fromJson(json);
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

  Future<AppRouterConfig> getConfig() async => AppRouterConfig.fromJson(await _get('/v1/config'));

  Future<void> putConfig(AppRouterConfig cfg) async {
    await _send('PUT', '/v1/config', cfg.toJson());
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

  Future<void> addTunnel(TunnelEntry t) => _send('POST', '/v1/tunnels', t.toJson());
  Future<void> updateTunnel(TunnelEntry t) => _send('PUT', '/v1/tunnels', t.toJson());
  Future<void> deleteTunnel(String name) async {
    final uri = Uri.parse('$baseUrl/v1/tunnels?name=${Uri.encodeQueryComponent(name)}');
    final res = await http.delete(uri, headers: _headers);
    _ensure(res);
  }

  Future<List<AddressEntry>> addressbook({String q = ''}) async {
    final json = await _get('/v1/addressbook${q.isEmpty ? '' : '?q=${Uri.encodeQueryComponent(q)}'}');
    return (json['entries'] as List? ?? [])
        .whereType<Map>()
        .map((e) => AddressEntry.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  Future<void> addHost(String host, String dest) =>
      _send('POST', '/v1/addressbook', {'host': host, 'destination': dest});

  Future<void> removeHost(String host) async {
    final uri = Uri.parse('$baseUrl/v1/addressbook?host=${Uri.encodeQueryComponent(host)}');
    final res = await http.delete(uri, headers: _headers);
    _ensure(res);
  }

  Future<Map<String, dynamic>> subscriptions() => _get('/v1/addressbook/subscriptions');

  Future<void> saveSubscriptions(String defaultUrl, List<String> subs) =>
      _send('PUT', '/v1/addressbook/subscriptions', {
        'defaulturl': defaultUrl,
        'subscriptions': subs,
      });

  Future<List<LogLine>> logs({String level = '', String q = ''}) async {
    final json = await _get('/v1/logs?limit=800&level=$level&q=${Uri.encodeQueryComponent(q)}');
    return (json['lines'] as List? ?? [])
        .whereType<Map>()
        .map((e) => LogLine.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  Future<void> clearLogs() => _post('/v1/logs/clear');

  Future<String> exportLogs() async {
    final res = await http.get(Uri.parse('$baseUrl/v1/logs/export'), headers: _headers);
    _ensure(res);
    return res.body;
  }

  Future<String> rawConfig() async => '${(await _get('/v1/config/raw'))['text'] ?? ''}';
  Future<String> rawTunnels() async => '${(await _get('/v1/tunnels/raw'))['text'] ?? ''}';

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

  Future<void> launchBrowser({String browserId = '', String url = ''}) =>
      _send('POST', '/v1/browser/launch', {'browserId': browserId, 'url': url});

  Future<Map<String, dynamic>> proxyHealth() => _get('/v1/proxy/health');

  Future<void> openDir(String which) => _send('POST', '/v1/open-dir', {'which': which});

  Future<Map<String, dynamic>> _get(String path) async {
    final res = await http.get(Uri.parse('$baseUrl$path'), headers: _headers);
    _ensure(res);
    return jsonDecode(res.body) as Map<String, dynamic>;
  }

  Future<void> _post(String path) async {
    final res = await http.post(Uri.parse('$baseUrl$path'), headers: _headers);
    _ensure(res);
  }

  Future<void> _send(String method, String path, Map<String, dynamic> body) async {
    final req = http.Request(method, Uri.parse('$baseUrl$path'))
      ..headers.addAll(_headers)
      ..body = jsonEncode(body);
    final res = await http.Response.fromStream(await req.send());
    _ensure(res);
  }

  void _ensure(http.Response res) {
    if (res.statusCode >= 300) {
      throw Exception('API ${res.statusCode}: ${res.body}');
    }
  }
}
