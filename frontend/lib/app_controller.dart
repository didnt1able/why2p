import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'api_client.dart';
import 'backend_launcher.dart';
import 'models.dart';

class AppController extends ChangeNotifier {
  AppController({BackendLauncher? launcher, this.demo = false})
      : _launcher = launcher ?? BackendLauncher();

  final BackendLauncher _launcher;
  final bool demo;

  ApiClient? api;
  StatusSnapshot status = StatusSnapshot();
  List<HostInterface> interfaces = [];
  List<TunnelEntry> tunnels = [];
  List<AddressEntry> hosts = [];
  List<BrowserInfo> browsers = [];
  List<LogLine> logs = [];
  List<Eepsite> eepsites = [];
  List<DestKey> keys = [];
  Map<String, String> demoFiles = {};
  String? error;
  bool connecting = true;
  ThemeMode themeMode = ThemeMode.system;
  Timer? _poll;

  Future<void> boot() async {
    if (demo) {
      connecting = false;
      status = StatusSnapshot(
        process: ProcessStatus(state: 'running', pid: 1, version: 'i2pd demo'),
        router: RouterStats(
          ready: true,
          netStatusText: 'OK',
          uptimeMs: 125000,
          inboundBps: 24000,
          outboundBps: 12000,
          knownPeers: 1800,
          activePeers: 42,
          floodfills: 210,
          participatingTunnels: 18,
          inboundTunnels: 6,
          outboundTunnels: 6,
          tunnelSuccessRate: 74,
        ),
        history: [
          BandwidthSample(t: 1, inboundBps: 8000, outboundBps: 4000),
          BandwidthSample(t: 2, inboundBps: 16000, outboundBps: 9000),
          BandwidthSample(t: 3, inboundBps: 24000, outboundBps: 12000),
        ],
        proxies: {
          'http': '127.0.0.1:4444',
          'socks': '127.0.0.1:4447',
          'sam': '127.0.0.1:7656',
        },
      );
      hosts = [
        AddressEntry(host: 'reg.i2p', destination: 'AAAA', source: 'subscription'),
        AddressEntry(host: 'forum.i2p', destination: 'BBBB', source: 'local'),
        AddressEntry(host: 'stats.i2p', destination: 'CCCC', source: 'hosts'),
      ];
      eepsites = [
        Eepsite(
          id: 'demo-site',
          name: 'Demo Site',
          slug: 'demo-site',
          mode: 'static',
          root: '/tmp/demo-site',
          localPort: 18090,
          keys: 'demo.dat',
          running: true,
          b32: 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.b32.i2p',
          destination: 'DEMOBASE64DESTINATION',
          localUrl: 'http://127.0.0.1:18090/',
        ),
      ];
      keys = [
        DestKey(
          name: 'demo.dat',
          path: '/tmp/demo.dat',
          b32: 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.b32.i2p',
          destination: 'DEMOBASE64DESTINATION',
        ),
      ];
      demoFiles = {'demo-site:index.html': '<h1>Welcome to your eepsite</h1>'};
      tunnels = [
        TunnelEntry(name: 'irc-out', type: 'client', port: '6668', destination: 'irc.ilita.i2p', keys: 'irc.dat'),
        TunnelEntry(name: 'website', type: 'http', host: '127.0.0.1', port: '8080', keys: 'website.dat'),
      ];
      notifyListeners();
      return;
    }
    try {
      final handle = await _launcher.start();
      api = ApiClient(baseUrl: handle.baseUrl, token: handle.token);
      connecting = false;
      await refreshAll();
      _poll = Timer.periodic(const Duration(milliseconds: 1500), (_) => refreshStatus());
    } catch (e) {
      connecting = false;
      error = '$e';
      notifyListeners();
    }
  }

  Future<void> refreshAll() async {
    await Future.wait([
      refreshStatus(),
      refreshInterfaces(),
      refreshTunnels(),
      refreshHosts(),
      refreshBrowsers(),
      refreshLogs(),
      refreshEepsites(),
      refreshKeys(),
    ]);
  }

  Future<void> refreshStatus() async {
    final client = api;
    if (client == null) return;
    try {
      status = await client.status();
      error = null;
    } catch (e) {
      error = '$e';
    }
    notifyListeners();
  }

  Future<void> refreshInterfaces() async {
    final client = api;
    if (client == null) return;
    interfaces = await client.interfaces();
    notifyListeners();
  }

  Future<void> refreshTunnels() async {
    final client = api;
    if (client == null) return;
    tunnels = await client.tunnels();
    notifyListeners();
  }

  Future<void> refreshHosts({String q = ''}) async {
    final client = api;
    if (client == null) return;
    hosts = await client.addressbook(q: q);
    notifyListeners();
  }

  Future<void> refreshBrowsers() async {
    final client = api;
    if (client == null) return;
    browsers = await client.browsers();
    notifyListeners();
  }

  Future<void> refreshLogs({String level = '', String q = ''}) async {
    final client = api;
    if (client == null) return;
    logs = await client.logs(level: level, q: q);
    notifyListeners();
  }

  Future<void> refreshEepsites() async {
    final client = api;
    if (client == null) return;
    eepsites = await client.eepsites();
    notifyListeners();
  }

  Future<void> refreshKeys() async {
    final client = api;
    if (client == null) return;
    keys = await client.keys();
    notifyListeners();
  }

  Future<void> createEepsite(Map<String, dynamic> body) async {
    if (demo) {
      final name = '${body['name'] ?? 'site'}';
      final slug = name.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-');
      eepsites = [
        ...eepsites,
        Eepsite(
          id: slug,
          name: name,
          slug: slug,
          mode: '${body['mode'] ?? 'static'}',
          root: '${body['root'] ?? '/tmp/$slug'}',
          localPort: 18091,
          keys: '${body['keys'] ?? '$slug.dat'}',
          running: true,
          b32: 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb.b32.i2p',
          localUrl: 'http://127.0.0.1:18091/',
        ),
      ];
      notifyListeners();
      return;
    }
    await run((api) async {
      await api.createEepsite(body);
    });
  }

  Future<void> setEepsiteRunning(String id, bool running) async {
    if (demo) {
      for (final site in eepsites) {
        if (site.id == id) site.running = running;
      }
      notifyListeners();
      return;
    }
    await run((api) => running ? api.startEepsite(id) : api.stopEepsite(id));
  }

  Future<void> deleteEepsite(String id) async {
    if (demo) {
      eepsites = eepsites.where((e) => e.id != id).toList();
      notifyListeners();
      return;
    }
    await run((api) => api.deleteEepsite(id));
  }

  Future<void> generateKey(String name) async {
    if (demo) {
      final file = name.endsWith('.dat') ? name : '$name.dat';
      keys = [
        ...keys,
        DestKey(name: file, b32: 'cccccccccccccccccccccccccccccccccccccccccccccccccccc.b32.i2p', destination: 'NEWKEYDEST'),
      ];
      notifyListeners();
      return;
    }
    await run((api) async {
      await api.generateKey(name);
    });
  }

  Future<void> deleteKey(String name) async {
    if (demo) {
      keys = keys.where((e) => e.name != name).toList();
      notifyListeners();
      return;
    }
    await run((api) => api.deleteKey(name));
  }

  Future<String> readSiteFile(String id, String path) async {
    if (demo) return demoFiles['$id:$path'] ?? '';
    return api!.readEepsiteFile(id, path);
  }

  Future<void> writeSiteFile(String id, String path, String text) async {
    if (demo) {
      demoFiles['$id:$path'] = text;
      notifyListeners();
      return;
    }
    await run((api) => api.writeEepsiteFile(id, path, text));
  }

  Future<void> deleteHost(String host) async {
    if (demo) {
      hosts = hosts.where((e) => e.host != host).toList();
      notifyListeners();
      return;
    }
    await run((api) => api.removeHost(host));
  }

  Future<void> run(Future<void> Function(ApiClient api) action) async {
    final client = api;
    if (client == null) return;
    try {
      await action(client);
      error = null;
      await refreshAll();
    } catch (e) {
      error = '$e';
      notifyListeners();
    }
  }

  void setTheme(ThemeMode mode) {
    themeMode = mode;
    notifyListeners();
  }

  Future<void> shutdown() async {
    _poll?.cancel();
    await _launcher.stop();
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }
}
