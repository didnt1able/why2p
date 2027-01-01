import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import 'api_client.dart';
import 'backend_launcher.dart';
import 'models.dart';
import 'open_url.dart';
import 'password_rules.dart';
import 'torrent_demo.dart';

class AppController extends ChangeNotifier {
  AppController({
    BackendLauncher? launcher,
    this.demo = false,
    this.forceWeb = false,
  }) : _launcher = launcher ?? BackendLauncher();

  final BackendLauncher _launcher;
  final bool demo;
  final bool forceWeb;

  ApiClient? api;
  StatusSnapshot status = StatusSnapshot();
  MetricsSnapshot metrics = MetricsSnapshot.unavailable();
  PeerQualitySnapshot peerQuality = PeerQualitySnapshot.empty();
  List<HostInterface> interfaces = [];
  List<TunnelEntry> tunnels = [];
  List<AddressEntry> hosts = [];
  String hostQuery = '';

  List<AddressEntry> get visibleHosts {
    final q = hostQuery.trim().toLowerCase();
    if (q.isEmpty) return hosts;
    return [
      for (final entry in hosts)
        if (entry.host.toLowerCase().contains(q) ||
            entry.destination.toLowerCase().contains(q))
          entry,
    ];
  }

  List<BrowserInfo> browsers = [];
  List<CustomBrowser> customBrowsers = [];
  List<LogLine> logs = [];
  List<Eepsite> eepsites = [];
  List<DestKey> keys = [];
  Map<String, String> demoFiles = {};
  Map<String, Map<String, dynamic>> demoStats = {};
  List<DirectorySite> directory = [];
  List<Map<String, dynamic>> tunnelPresets = [];
  List<Map<String, dynamic>> perfPresets = [];
  DesktopSettings settings = DesktopSettings();
  UpdateStatus updateStatus = UpdateStatus();
  Timer? _updatePoll;
  RouteReport route = RouteReport();
  String diagnosticsStatus = 'OK';
  String diagnosticsPort = '0';
  bool diagnosticsUpnp = true;
  String reachabilityLabel = 'OK';
  String reachabilityExplanation = '';
  String reachabilityDetail = '';
  List<LiveTunnel> liveTunnels = [];
  List<Map<String, dynamic>> torrents = [];
  final Set<String> expandedTorrentIds = {};
  String torrentDownloadDir = '';
  String selectedTorrentId = '';
  Map<String, dynamic> torrentSession = {};
  Map<String, dynamic> torrentLimits = {};
  Map<String, Map<String, dynamic>> torrentDetails = {};
  bool samEnabled = false;
  bool samReady = false;
  String samAddress = '127.0.0.1:7656';
  String httpProxyAddress = '127.0.0.1:4444';
  List<Map<String, dynamic>> torrentClients = [];
  Map<String, dynamic> natpmp = {};
  bool routeChecking = false;
  DateTime? routeCheckedAt;
  bool trayAvailable = false;
  String? error;
  bool connecting = true;
  bool webMode = false;
  bool needsLogin = false;
  bool needsSetup = false;
  bool authenticated = false;
  ThemeMode themeMode = ThemeMode.system;
  String accent = 'teal';
  bool ephemeralBrowser = false;
  bool logsLive = false;
  String logsLevel = 'all';
  String logsComponent = 'all';
  String logsQuery = '';
  bool logsFollowing = true;
  bool logsWrapLines = false;
  NetworkFormDraft? networkDraft;
  TunnelFormDraft? tunnelDraft;
  String visiblePage = 'dashboard';
  Timer? _poll;
  bool _quitting = false;
  bool _refreshingStatus = false;
  bool _refreshingTorrentDetail = false;
  String _pendingTorrentDetailId = '';
  bool _refreshingLogs = false;
  DateTime? _torrentClientsAt;
  bool exitRequested = false;

  void setVisiblePage(String page) {
    visiblePage = page;
  }

  int get activeTorrentCount => torrents.where((item) {
    final state = '${item['state'] ?? ''}'.toLowerCase();
    return state != 'paused' && state != 'stopped' && state != 'idle';
  }).length;

  Future<void> boot() async {
    if (demo) {
      connecting = false;
      themeMode = ThemeMode.dark;
      settings.themeMode = 'dark';
      updateStatus = UpdateStatus.demoUpToDate();
      metrics = MetricsSnapshot.unavailable(
        'Demo mode does not invent router metrics.',
      );
      peerQuality = PeerQualitySnapshot.empty(
        'Peer profiles appear after i2pd builds tunnels and writes peerProfiles/.',
      );
      final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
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
          for (var i = 12; i >= 0; i--)
            BandwidthSample(
              t: now - i * 5,
              inboundBps: 24000 - i * 1200,
              outboundBps: 12000 - i * 600,
            ),
        ],
        proxies: {
          'http': '127.0.0.1:4444',
          'socks': '127.0.0.1:4447',
          'sam': '127.0.0.1:7656',
          'pac': 'http://127.0.0.1:18080/proxy.pac',
        },
      );
      hosts = [
        AddressEntry(
          host: 'reg.i2p',
          destination: 'AAAA',
          source: 'subscription',
        ),
        AddressEntry(host: 'forum.i2p', destination: 'BBBB', source: 'local'),
        AddressEntry(host: 'stats.i2p', destination: 'CCCC', source: 'hosts'),
      ];
      hostQuery = '';
      interfaces = [
        HostInterface(
          name: 'eth0',
          up: true,
          loopback: false,
          pointToPoint: false,
          addresses: ['192.168.1.20'],
        ),
        HostInterface(
          name: 'wg0',
          up: true,
          loopback: false,
          pointToPoint: true,
          addresses: ['10.8.0.2'],
        ),
      ];
      eepsites = [
        Eepsite(
          id: 'field-notes',
          name: 'Field Notes',
          slug: 'field-notes',
          mode: 'static',
          root: '/tmp/field-notes',
          localPort: 41207,
          keys: 'field-notes.dat',
          running: true,
          b32: 'op1r13hg4m35rgarzfh5jbeoetj2sqy3ahvpk3scfaz6ghqkpcxa.b32.i2p',
          destination: 'FIELDNOTESDESTINATION',
          localUrl: 'http://127.0.0.1:41207/',
          vanityHost: 'fieldnotes.i2p',
          directoryListing: false,
          custom404: '404.html',
          readOnly: true,
          rateLimit: 120,
          securityHeaders: true,
          requestsPerMin: 14.2,
          sparkline: const [2, 3, 2, 4, 5, 4, 6, 7, 6, 8, 9, 11],
          health: 'built',
          tunnel: 'eepsite-field-notes',
        ),
        Eepsite(
          id: 'why2p-docs',
          name: 'why2p Docs',
          slug: 'why2p-docs',
          mode: 'static',
          root: '/tmp/why2p-docs',
          localPort: 41208,
          keys: 'why2p-docs.dat',
          running: true,
          b32: 'pbsh3tr5nz2ruk3q4b32i2pexampledocsxxxxxxxxxxxxxxxxxx.b32.i2p',
          destination: 'WHY2PDOCSDESTINATION',
          localUrl: 'http://127.0.0.1:41208/',
          vanityHost: 'why2p.i2p',
          requestsPerMin: 6.8,
          sparkline: const [1, 1, 2, 2, 3, 2, 3, 4, 3, 4, 5, 4],
          health: 'built',
        ),
        Eepsite(
          id: 'chibisafe',
          name: 'Chibisafe',
          slug: 'chibisafe',
          mode: 'proxy',
          proxyPort: 24424,
          localPort: 41209,
          keys: 'chibisafe.dat',
          running: true,
          b32: 'fdtq4r5oeg2ojkyza4b32i2pexampleproxyxxxxxxxxxxxxxxxx.b32.i2p',
          destination: 'CHIBISAFEDESTINATION',
          localUrl: 'http://127.0.0.1:41209/',
          rewriteOrigin: true,
          requestsPerMin: 3.1,
          sparkline: const [1, 0, 1, 2, 1, 1, 2, 2, 1, 2, 3, 2],
          health: 'built',
        ),
        Eepsite(
          id: 'iso-mirror',
          name: 'ISO Mirror',
          slug: 'iso-mirror',
          mode: 'static',
          root: '/tmp/iso-mirror',
          localPort: 41210,
          keys: 'iso-mirror.dat',
          running: true,
          b32: 'aakuoyldps4ohgfya4b32i2pexamplemirrorxxxxxxxxxxxxxxx.b32.i2p',
          destination: 'ISOMIRRORDESTINATION',
          localUrl: 'http://127.0.0.1:41210/',
          vanityHost: 'mirror.i2p',
          directoryListing: true,
          requestsPerMin: 1.4,
          sparkline: const [0, 1, 0, 1, 1, 0, 1, 1, 2, 1, 1, 1],
          health: 'built',
        ),
        Eepsite(
          id: 'photo-journal',
          name: 'Photo Journal',
          slug: 'photo-journal',
          mode: 'static',
          root: '/tmp/photo-journal',
          localPort: 41211,
          keys: 'photo-journal.dat',
          running: false,
          b32: 'qstovze46b4poybvq4b32i2pexamplephotoxxxxxxxxxxxxxxxx.b32.i2p',
          destination: 'PHOTOJOURNALDESTINATION',
          localUrl: 'http://127.0.0.1:41211/',
          sparkline: const [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
          health: 'stopped',
        ),
        Eepsite(
          id: 'stats-dashboard',
          name: 'Stats Dashboard',
          slug: 'stats-dashboard',
          mode: 'proxy',
          proxyPort: 3000,
          localPort: 41212,
          keys: 'stats-dashboard.dat',
          running: true,
          b32: 'rxwik77uma4v2avma4b32i2pexamplestatsxxxxxxxxxxxxxxxx.b32.i2p',
          destination: 'STATSDASHDESTINATION',
          localUrl: 'http://127.0.0.1:41212/',
          rewriteOrigin: true,
          requestsPerMin: 0.6,
          sparkline: const [1, 1, 0, 1, 0, 0, 1, 0, 1, 0, 0, 1],
          health: 'degraded',
        ),
      ];
      keys = [
        DestKey(
          name: 'field-notes.dat',
          path: '/tmp/field-notes.dat',
          b32: 'op1r13hg4m35rgarzfh5jbeoetj2sqy3ahvpk3scfaz6ghqkpcxa.b32.i2p',
          destination: 'FIELDNOTESDESTINATION',
        ),
        DestKey(
          name: 'why2p-docs.dat',
          path: '/tmp/why2p-docs.dat',
          b32: 'pbsh3tr5nz2ruk3q4b32i2pexampledocsxxxxxxxxxxxxxxxxxx.b32.i2p',
          destination: 'WHY2PDOCSDESTINATION',
        ),
      ];
      demoFiles = {
        'field-notes:index.html':
            '<h1>Field Notes</h1><p>Trail logs and sunrise sketches.</p>',
        'field-notes:style.css': 'body{font-family:Georgia,serif}',
        'field-notes:404.html':
            '<h1>Not found</h1><p>That trail is unmarked.</p>',
        'why2p-docs:index.html': '<h1>why2p Docs</h1><p>Local I2P notes.</p>',
      };
      demoStats = {
        'field-notes': _demoFieldNotesStats(),
        'why2p-docs': {
          'hits': 820,
          'bytes': 2400000,
          'requestsPerMin': 6.8,
          'requests24h': 820,
          'bytes24h': 2400000,
          'errors24h': 4,
          'sparkline': [1, 1, 2, 2, 3, 2, 3, 4, 3, 4, 5, 4],
          'recent': [
            {
              'time': '2026-12-23T18:20:01Z',
              'method': 'GET',
              'path': '/',
              'status': 200,
              'bytes': 2048,
              'durationMs': 18,
            },
          ],
        },
      };
      tunnels = [
        TunnelEntry(
          name: 'irc-out',
          type: 'client',
          port: '6668',
          destination: 'irc.ilita.i2p',
          keys: 'irc.dat',
        ),
        TunnelEntry(
          name: 'website',
          type: 'http',
          host: '127.0.0.1',
          port: '8080',
          keys: 'website.dat',
          b32: 'wwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwww.b32.i2p',
        ),
      ];
      directory = [
        DirectorySite(
          host: 'stats.i2p',
          name: 'stats.i2p',
          category: 'stats',
          description: 'Network statistics and jump services.',
        ),
        DirectorySite(
          host: 'reg.i2p',
          name: 'reg.i2p',
          category: 'reg',
          description: 'Register a human-readable .i2p hostname.',
        ),
        DirectorySite(
          host: 'notbob.i2p',
          name: 'notbob.i2p',
          category: 'search',
          description: 'Community search engine.',
        ),
        DirectorySite(
          host: 'identiguy.i2p',
          name: 'identiguy.i2p',
          category: 'reg',
          description: 'Addressbook subscription and hostname lookup.',
        ),
        DirectorySite(
          host: 'i2pforum.i2p',
          name: 'i2pforum.i2p',
          category: 'forums',
          description: 'Community discussion forum.',
        ),
        DirectorySite(
          host: 'git.idk.i2p',
          name: 'git.idk.i2p',
          category: 'git',
          description: 'Public Git hosting over I2P.',
        ),
        DirectorySite(
          host: 'postman.i2p',
          name: 'postman.i2p',
          category: 'mail',
          description: 'I2P mail portal.',
        ),
        DirectorySite(
          host: 'tracker2.postman.i2p',
          name: 'tracker2.postman.i2p',
          category: 'trackers',
          description: 'Community BitTorrent tracker.',
        ),
      ];
      tunnelPresets = [
        {
          'id': 'irc',
          'name': 'I2P IRC client',
          'description': 'Local IRC client tunnel.',
          'tunnel': {
            'name': 'irc',
            'type': 'client',
            'port': '6668',
            'destination': 'irc.ilita.i2p',
            'keys': 'irc.dat',
          },
        },
        {
          'id': 'ssh-client',
          'name': 'SSH over I2P client',
          'description': 'Connect to a remote I2P SSH destination.',
          'tunnel': {
            'name': 'ssh-client',
            'type': 'client',
            'port': '2222',
            'destination': 'example.i2p',
          },
        },
        {
          'id': 'ssh-server',
          'name': 'SSH over I2P server',
          'description': 'Publish local SSH as an I2P server tunnel.',
          'tunnel': {
            'name': 'ssh-server',
            'type': 'server',
            'host': '127.0.0.1',
            'port': '22',
            'keys': 'ssh-server.dat',
          },
        },
        {
          'id': 'git',
          'name': 'Git over I2P',
          'description': 'Client tunnel for I2P Git hosts.',
          'tunnel': {
            'name': 'git',
            'type': 'client',
            'port': '9418',
            'destination': 'git.idk.i2p',
          },
        },
        {
          'id': 'http-server',
          'name': 'HTTP Server',
          'description': 'Publish a local website.',
          'tunnel': {
            'name': 'website',
            'type': 'http',
            'host': '127.0.0.1',
            'port': '8080',
            'keys': 'website.dat',
          },
        },
        {
          'id': 'socks',
          'name': 'SOCKS5 Client',
          'description': 'Extra local SOCKS5 proxy.',
          'tunnel': {'name': 'socks-alt', 'type': 'socks', 'port': '14447'},
        },
        {
          'id': 'sam',
          'name': 'SAM / qBittorrent helper',
          'description': 'Enable the local SAM bridge on 127.0.0.1:7656.',
        },
      ];
      perfPresets = [
        {
          'id': 'stealth',
          'name': 'Stealth',
          'bandwidth': '256',
          'share': 40,
          'notransit': true,
          'floodfill': false,
          'summary': 'No transit, modest bandwidth, 3-hop tunnels.',
        },
        {
          'id': 'balanced',
          'name': 'Balanced',
          'bandwidth': 'L',
          'share': 100,
          'notransit': false,
          'floodfill': false,
          'summary': 'Default desktop balance.',
        },
        {
          'id': 'fast',
          'name': 'Fast',
          'bandwidth': 'X',
          'share': 100,
          'notransit': false,
          'floodfill': false,
          'summary': 'Higher bandwidth and tunnel counts.',
        },
        {
          'id': 'floodfill',
          'name': 'High-Share / Floodfill',
          'bandwidth': 'X',
          'share': 100,
          'notransit': false,
          'floodfill': true,
          'summary': 'Share more capacity.',
        },
      ];
      route = RouteReport(
        ifname: 'wg0',
        ipv4: '10.8.0.2',
        defaultIfname: 'eth0',
        isDefaultRoute: false,
        routedVia: 'wg0',
        routeLine: '1.1.1.1 from 10.8.0.2 dev wg0 table main',
        ruleLine: 'from 10.8.0.2 lookup 100',
        table: '100',
        status: 'warning',
        warning: 'wg0 is not the default route (currently eth0). Add policy routing so return traffic leaves through the same interface.',
        commands: const [
          'sudo ip rule add from 10.8.0.2/32 table 100',
          'sudo ip route add default dev wg0 table 100',
        ],
      );
      liveTunnels = [
        LiveTunnel(
          direction: 'inbound',
          id: '4102',
          state: 'established',
          bytes: '1.25 KiB',
          hops: [
            LiveHop(label: 'abcd', role: 'gateway'),
            LiveHop(label: 'efgh', role: 'participant'),
            LiveHop(label: 'You', role: 'endpoint'),
          ],
        ),
        LiveTunnel(
          direction: 'outbound',
          id: '8821',
          state: 'expiring',
          bytes: '4.00 KiB',
          hops: [
            LiveHop(label: 'You', role: 'gateway'),
            LiveHop(label: 'ijkl', role: 'participant'),
            LiveHop(label: 'mnop', role: 'endpoint'),
          ],
        ),
        LiveTunnel(
          direction: 'transit',
          id: '77',
          state: 'established',
          bytes: '512 B',
          hops: [
            LiveHop(label: 'Peer', role: 'gateway'),
            LiveHop(label: 'You', role: 'participant'),
            LiveHop(label: 'qrst', role: 'endpoint'),
          ],
        ),
      ];
      status.config.ifname = 'wg0';
      status.config.addressbookDefaultUrl = 'http://shx5vqsw7usdaunyzr2qmes2fq37oumybpudrd4jjj4e4vk4uusa.b32.i2p/hosts.txt';
      status.config.addressbookSubscriptions = 'http://reg.i2p/hosts.txt,http://identiguy.i2p/hosts.txt,http://stats.i2p/cgi-bin/newhosts.txt';
      status.config.httpproxy = ServiceConfig(
        enabled: true,
        address: '127.0.0.1',
        port: 4444,
      );
      status.config.socksproxy = ServiceConfig(
        enabled: true,
        address: '127.0.0.1',
        port: 4447,
      );
      status.config.sam = ServiceConfig(
        enabled: true,
        address: '127.0.0.1',
        port: 7656,
      );
      status.config.i2cp = ServiceConfig(
        enabled: false,
        address: '127.0.0.1',
        port: 7654,
      );
      status.config.bob = ServiceConfig(
        enabled: false,
        address: '127.0.0.1',
        port: 2827,
      );
      status.config.i2pcontrol = ServiceConfig(
        enabled: true,
        address: '127.0.0.1',
        port: 7650,
      );
      status.config.webconsole = ServiceConfig(
        enabled: true,
        address: '127.0.0.1',
        port: 7070,
      );
      torrents = demoTorrents();
      selectedTorrentId = 'demo';
      torrentDetails = {
        for (final item in torrents) '${item['id']}': demoTorrentDetail(item),
      };
      torrentLimits = {
        'downLimit': 0,
        'upLimit': 0,
        'altDownLimit': 5242880,
        'altUpLimit': 1048576,
        'altEnabled': false,
      };
      torrentSession = {
        'downSpeed': 2516582,
        'upSpeed': 584704,
        'peers': 27,
        'active': 4,
        'total': torrents.length,
        'freeSpace': 442918502400,
        'downloadDir': '/home/demo/Downloads/I2P-Torrents',
        'limits': torrentLimits,
      };
      torrentDownloadDir = '/home/demo/Downloads/I2P-Torrents';
      samEnabled = true;
      samReady = true;
      torrentClients = [
        {
          'id': 'qbittorrent',
          'name': 'qBittorrent',
          'installed': false,
          'summary': 'Apply I2P-only settings, then restart qBittorrent.',
        },
        {
          'id': 'biglybt',
          'name': 'BiglyBT',
          'installed': false,
          'summary': 'Point the I2P plugin at SAMv3 and the HTTP proxy.',
        },
      ];
      natpmp = {
        'enabled': false,
        'gateway': '',
        'externalIp': '',
        'tcpPort': 0,
        'udpPort': 0,
        'error': '',
        'gatewayUsed': '',
        'lastSync': '',
      };
      diagnosticsStatus = 'OK';
      reachabilityLabel = 'OK';
      reachabilityExplanation =
          'Reachable — peers can connect directly on port auto.';
      reachabilityDetail = 'In this state for 2m';
      diagnosticsPort = status.config.port.isEmpty
          ? 'auto'
          : status.config.port;
      diagnosticsUpnp = status.config.upnp;
      logs = [
        LogLine(
          raw: '18:41:02@router/info - Router started, version 2.58.0',
          level: 'info',
        ),
        LogLine(
          raw: '18:41:03@netdb/info - Loaded 2,391 router infos from netDb',
          level: 'info',
        ),
        LogLine(
          raw: '18:41:05@httpproxy/info - HTTP proxy listening on 127.0.0.1:4444',
          level: 'info',
        ),
        LogLine(
          raw: '18:41:07@socks/info - SOCKS proxy listening on 127.0.0.1:4447',
          level: 'info',
        ),
        LogLine(
          raw: '18:41:08@sam/info - SAM bridge ready on 127.0.0.1:7656',
          level: 'info',
        ),
        LogLine(
          raw: '18:41:19@tunnel/warn - Build request expired (inbound), rebuilding',
          level: 'warn',
        ),
        LogLine(raw: 'INFO Router ready', level: 'info'),
        LogLine(
          raw: '19:34:17@ntcp2/error - Failed to connect to peer: connection refused',
          level: 'error',
        ),
      ];
      browsers = [
        BrowserInfo(
          id: 'firefox',
          name: 'Firefox',
          kind: 'firefox',
          source: 'native',
        ),
        BrowserInfo(
          id: 'librewolf',
          name: 'LibreWolf',
          kind: 'firefox',
          source: 'flatpak',
        ),
        BrowserInfo(
          id: 'zen',
          name: 'Zen Browser',
          kind: 'firefox',
          source: 'flatpak',
        ),
        BrowserInfo(
          id: 'brave',
          name: 'Brave',
          kind: 'chromium',
          source: 'native',
        ),
        BrowserInfo(
          id: 'chrome',
          name: 'Google Chrome',
          kind: 'chromium',
          source: 'flatpak',
        ),
        BrowserInfo(
          id: 'qutebrowser',
          name: 'qutebrowser',
          kind: 'generic',
          source: 'desktop',
        ),
        BrowserInfo(
          id: 'custom-nyxt',
          name: 'Nyxt',
          kind: 'generic',
          source: 'custom',
          path: '/opt/nyxt/nyxt',
        ),
      ];
      customBrowsers = [
        CustomBrowser(
          id: 'custom-nyxt',
          name: 'Nyxt',
          kind: 'generic',
          path: '/opt/nyxt/nyxt',
        ),
      ];
      notifyListeners();
      return;
    }
    try {
      if (kIsWeb || forceWeb) {
        webMode = true;
        api = ApiClient(
          baseUrl: forceWeb && !kIsWeb ? 'http://127.0.0.1' : Uri.base.origin,
          token: '',
          onUnauthorized: _onUnauthorized,
        );
        final auth = await api!.authStatus();
        webMode = auth.webMode || webMode;
        authenticated = auth.authenticated;
        needsSetup = auth.needsSetup;
        if (auth.needsSetup) {
          needsLogin = false;
          authenticated = false;
          connecting = false;
          notifyListeners();
          return;
        }
        if (auth.authRequired && !auth.authenticated) {
          needsLogin = true;
          connecting = false;
          notifyListeners();
          return;
        }
      } else {
        final handle = await _launcher.start();
        api = ApiClient(
          baseUrl: handle.baseUrl,
          token: handle.token,
          onUnauthorized: _onUnauthorized,
        );
        authenticated = true;
      }
      connecting = false;
      await refreshAll();
      _poll = Timer.periodic(
        const Duration(milliseconds: 1500),
        (_) => refreshStatus(),
      );
      if (!webMode) {
        unawaited(_trayLoop());
      }
    } catch (e) {
      connecting = false;
      error = '$e';
      notifyListeners();
    }
  }

  void _onUnauthorized() {
    if (!webMode) return;
    if (needsSetup) return;
    needsLogin = true;
    authenticated = false;
    notifyListeners();
  }

  Future<String?> login(String password) async {
    final client = api;
    if (client == null) return 'Backend is not connected';
    try {
      await client.login(password);
      needsLogin = false;
      authenticated = true;
      connecting = true;
      notifyListeners();
      connecting = false;
      await refreshAll();
      _poll?.cancel();
      _poll = Timer.periodic(
        const Duration(milliseconds: 1500),
        (_) => refreshStatus(),
      );
      notifyListeners();
      return null;
    } catch (e) {
      return 'Could not sign in';
    }
  }

  Future<void> openI2PUrl(String url, {bool ephemeral = false}) async {
    final target = url.trim();
    if (target.isEmpty) return;
    if (demo) return;
    if (kIsWeb || webMode) {
      await openExternalUrl(target);
      return;
    }
    await run(
      (api) => api.launchBrowser(
        browserId: selectedBrowserId,
        url: target,
        ephemeral: ephemeral,
      ),
    );
  }

  Future<void> _enterAuthenticatedWebSession() async {
    needsSetup = false;
    needsLogin = false;
    authenticated = true;
    connecting = true;
    notifyListeners();
    connecting = false;
    await refreshAll();
    _poll?.cancel();
    _poll = Timer.periodic(
      const Duration(milliseconds: 1500),
      (_) => refreshStatus(),
    );
    notifyListeners();
  }

  Future<String?> completeSetup(String password, String confirm) async {
    final invalid = validateNewPassword(password, confirm);
    if (invalid != null) return invalid;
    if (demo) {
      needsSetup = false;
      needsLogin = false;
      authenticated = true;
      notifyListeners();
      return null;
    }
    final client = api;
    if (client == null) return 'Backend is not connected';
    try {
      await client.setupPassword(password);
      await _enterAuthenticatedWebSession();
      return null;
    } catch (e) {
      try {
        final auth = await client.authStatus();
        if (!auth.needsSetup) {
          needsSetup = false;
          if (auth.authenticated) {
            await _enterAuthenticatedWebSession();
            return null;
          }
          needsLogin = true;
          authenticated = false;
          notifyListeners();
          return 'Password already set. Sign in to continue.';
        }
      } catch (_) {}
      return 'Could not save the password';
    }
  }

  Future<void> logout() async {
    final client = api;
    if (client != null) {
      try {
        await client.logout();
      } catch (_) {}
    }
    authenticated = false;
    needsLogin = webMode;
    notifyListeners();
  }

  Future<void> refreshAll() async {
    await refreshStatus();
    await Future.wait([
      refreshInterfaces(),
      refreshTunnels(),
      refreshHosts(),
      refreshBrowsers(),
      refreshEepsites(),
      refreshKeys(),
      refreshHub(),
      refreshUpdateStatus(),
    ]);
  }

  Future<void> refreshUpdateStatus() async {
    if (demo) return;
    final client = api;
    if (client == null) return;
    try {
      updateStatus = await client.updateStatus();
      notifyListeners();
    } catch (_) {}
  }

  Future<void> checkForUpdates() async {
    if (demo) {
      updateStatus = UpdateStatus.demoUpToDate();
      notifyListeners();
      return;
    }
    final client = api;
    if (client == null) return;
    updateStatus = UpdateStatus(
      currentVersion: updateStatus.currentVersion,
      latestVersion: updateStatus.latestVersion,
      updateAvailable: updateStatus.updateAvailable,
      releaseName: updateStatus.releaseName,
      releaseUrl: updateStatus.releaseUrl,
      releaseNotes: updateStatus.releaseNotes,
      publishedAt: updateStatus.publishedAt,
      assetName: updateStatus.assetName,
      assetUrl: updateStatus.assetUrl,
      assetSize: updateStatus.assetSize,
      assetSha256: updateStatus.assetSha256,
      appImagePath: updateStatus.appImagePath,
      canSelfUpdate: updateStatus.canSelfUpdate,
      state: 'checking',
      downloadedBytes: updateStatus.downloadedBytes,
      totalBytes: updateStatus.totalBytes,
    );
    notifyListeners();
    try {
      updateStatus = await client.checkUpdate();
      error = null;
    } catch (e) {
      updateStatus = UpdateStatus(
        currentVersion: updateStatus.currentVersion,
        state: 'error',
        error: '$e',
        canSelfUpdate: updateStatus.canSelfUpdate,
        appImagePath: updateStatus.appImagePath,
      );
    }
    notifyListeners();
  }

  Future<void> installUpdate() async {
    if (demo) {
      updateStatus = UpdateStatus(
        currentVersion: updateStatus.currentVersion,
        latestVersion: updateStatus.latestVersion.isEmpty
            ? 'v0.2.2'
            : updateStatus.latestVersion,
        updateAvailable: true,
        releaseName: updateStatus.releaseName,
        releaseUrl: updateStatus.releaseUrl,
        releaseNotes: updateStatus.releaseNotes,
        assetName: 'I2PD-Desktop-x86_64.AppImage',
        assetSize: updateStatus.assetSize == 0
            ? 23607800
            : updateStatus.assetSize,
        canSelfUpdate: true,
        state: 'ready_to_restart',
        downloadedBytes: 23607800,
        totalBytes: 23607800,
      );
      notifyListeners();
      return;
    }
    final client = api;
    if (client == null) return;
    try {
      updateStatus = await client.installUpdate();
      error = null;
      _startUpdatePoll();
    } catch (e) {
      error = '$e';
    }
    notifyListeners();
  }

  Future<void> restartAfterUpdate() async {
    if (demo) return;
    final client = api;
    if (client == null) return;
    try {
      updateStatus = await client.restartAfterUpdate();
      error = null;
      // The old window must quit even when close-to-tray is enabled so the
      // updated AppImage can take the single-instance lock.
      exitRequested = true;
    } catch (e) {
      error = '$e';
    }
    notifyListeners();
  }

  void _startUpdatePoll() {
    _updatePoll?.cancel();
    _updatePoll = Timer.periodic(const Duration(milliseconds: 400), (_) async {
      await refreshUpdateStatus();
      final state = updateStatus.state;
      if (state != 'downloading' &&
          state != 'verifying' &&
          state != 'checking') {
        _updatePoll?.cancel();
        _updatePoll = null;
      }
    });
  }

  Future<void> refreshHub() async {
    final client = api;
    if (client == null) return;
    directory = await client.directory();
    tunnelPresets = await client.tunnelPresets();
    perfPresets = await client.perfPresets();
    final payload = await client.desktopSettingsPayload();
    settings = DesktopSettings.fromJson(
      Map<String, dynamic>.from(payload['settings'] as Map? ?? {}),
    );
    trayAvailable = payload['trayAvailable'] == true;
    accent = settings.accent;
    themeMode = switch (settings.themeMode) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system,
    };
    if (settings.torrentsLayout.isEmpty) {
      settings.torrentsLayout = 'classic';
    }
    settings.browserId = settings.browserId.trim();
    ephemeralBrowser = settings.ephemeralBrowser;
    await refreshDiagnostics(status.config.ifname);
  }

  Future<String> refreshDiagnostics([String ifname = '']) async {
    routeChecking = true;
    notifyListeners();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    String summary;
    try {
      if (demo) {
        if (ifname.isEmpty) {
          route = RouteReport(
            isDefaultRoute: true,
            routeLine: 'dev default',
            table: 'main',
            status: 'ok',
          );
        } else {
          route = RouteReport(
            ifname: ifname,
            ipv4: '10.8.0.2',
            defaultIfname: 'eth0',
            isDefaultRoute: false,
            routedVia: ifname,
            routeLine: '1.1.1.1 from 10.8.0.2 dev $ifname table main',
            ruleLine: 'from 10.8.0.2 lookup 100',
            table: '100',
            status: 'warning',
            warning:
                '$ifname is not the default route (currently eth0). Add policy routing so return traffic leaves through the same interface.',
            commands: [
              'sudo ip rule add from 10.8.0.2/32 table 100',
              'sudo ip route add default dev $ifname table 100',
            ],
          );
        }
      } else {
        final client = api;
        if (client == null) {
          summary = 'Backend is not connected';
          return summary;
        }
        final diag = await client.diagnostics(
          ifname: ifname.isEmpty ? status.config.ifname : ifname,
        );
        route = RouteReport.fromJson(
          Map<String, dynamic>.from(diag['route'] as Map? ?? {}),
        );
        diagnosticsStatus =
            '${diag['netStatus'] ?? status.router.netStatusText}';
        diagnosticsPort = '${diag['port'] ?? status.config.port}';
        diagnosticsUpnp = diag['upnp'] != false;
        final reach = diag['reachability'];
        if (reach is Map) {
          reachabilityLabel = '${reach['label'] ?? diagnosticsStatus}';
          reachabilityExplanation = '${reach['explanation'] ?? ''}';
          reachabilityDetail = '${reach['detail'] ?? ''}';
        }
      }
      if (reachabilityLabel.toLowerCase() == 'unknown') {
        reachabilityLabel = 'Checking';
      }
      if (diagnosticsStatus.toLowerCase() == 'unknown') {
        diagnosticsStatus = reachabilityLabel;
      }
      routeCheckedAt = DateTime.now();
      summary = _routeSummary();
    } catch (e) {
      summary = 'Route check failed: $e';
      error = '$e';
    } finally {
      routeChecking = false;
      notifyListeners();
    }
    return summary;
  }

  String _routeSummary() {
    final verdict = route.isDefaultRoute ? 'OK' : 'Warning';
    final iface = route.ifname.isEmpty ? 'default route' : route.ifname;
    final via = route.routeLine.isEmpty ? route.routedVia : route.routeLine;
    final table = route.table.isEmpty ? '' : ' table ${route.table}';
    return '$verdict: $iface ${route.ipv4} $via$table'.trim();
  }

  Future<void> pollTray() async {
    if (_quitting) return;
    final client = api;
    if (client == null) {
      await Future<void>.delayed(const Duration(milliseconds: 400));
      return;
    }
    try {
      final json = await client.desktopEvents(wait: true);
      if (_quitting) return;
      trayAvailable = json['trayAvailable'] == true;
      final actions = (json['actions'] as List? ?? []).map((e) => '$e');
      for (final action in actions) {
        pendingTrayAction = action;
        notifyListeners();
      }
    } catch (_) {
      if (_quitting) return;
      await Future<void>.delayed(const Duration(milliseconds: 400));
    }
  }

  String? pendingTrayAction;

  String? takeTrayAction() {
    final action = pendingTrayAction;
    pendingTrayAction = null;
    return action;
  }

  Future<void> refreshStatus() async {
    final client = api;
    if (client == null) return;
    if (_refreshingStatus) return;
    _refreshingStatus = true;
    try {
      status = await client.status();
      if (status.webMode) webMode = true;
      liveTunnels = status.liveTunnels;
      if (visiblePage == 'metrics') {
        try {
          metrics = await client.metrics();
        } catch (_) {
          metrics = MetricsSnapshot.unavailable(
            'Router metrics could not be read.',
          );
        }
        try {
          peerQuality = await client.peerQuality();
        } catch (_) {
          peerQuality = PeerQualitySnapshot(
            summary: metrics.peerQuality.available
                ? metrics.peerQuality
                : PeerQualitySummary(reason: 'Peer quality could not be read.'),
          );
        }
      }
      if (status.reachability.label.isNotEmpty) {
        reachabilityLabel = status.reachability.label;
        reachabilityExplanation = status.reachability.explanation;
        reachabilityDetail = status.reachability.detail;
        diagnosticsStatus = status.reachability.label;
      }
      if (reachabilityLabel.toLowerCase() == 'unknown') {
        reachabilityLabel = 'Checking';
        diagnosticsStatus = 'Checking';
      }
      error = null;
      await refreshTorrents();
      if (visiblePage == 'torrents' && selectedTorrentId.isNotEmpty) {
        await refreshTorrentDetail(selectedTorrentId);
      }
      if (visiblePage == 'network') {
        await refreshNatPMP();
      }
    } catch (e) {
      error = '$e';
    } finally {
      _refreshingStatus = false;
    }
    notifyListeners();
  }

  void setLogsLive(bool value) {
    logsLive = value;
  }

  void markChanged() => notifyListeners();

  Future<void> _trayLoop() async {
    while (!_quitting) {
      await pollTray();
    }
  }

  Future<void> refreshTorrents() async {
    final client = api;
    if (client == null || demo) return;
    try {
      final json = await client.torrents();
      torrents = (json['torrents'] as List? ?? [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
      torrentDownloadDir = '${json['downloadDir'] ?? torrentDownloadDir}';
      if (json['session'] is Map) {
        torrentSession = Map<String, dynamic>.from(json['session'] as Map);
      }
      if (json['limits'] is Map) {
        torrentLimits = Map<String, dynamic>.from(json['limits'] as Map);
      }
      if (selectedTorrentId.isEmpty && torrents.isNotEmpty) {
        selectedTorrentId = '${torrents.first['id']}';
      }
      final sam = json['sam'];
      if (sam is Map) {
        samEnabled = sam['enabled'] == true;
        samReady = sam['ready'] == true;
        samAddress = '${sam['address'] ?? samAddress}';
        httpProxyAddress = '${sam['proxy'] ?? httpProxyAddress}';
      }
      final clientsStale =
          _torrentClientsAt == null ||
          DateTime.now().difference(_torrentClientsAt!) >
              const Duration(seconds: 30);
      if (clientsStale || torrentClients.isEmpty) {
        final clients = await client.torrentClients();
        torrentClients = (clients['clients'] as List? ?? [])
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        _torrentClientsAt = DateTime.now();
      }
    } catch (e) {
      error = '$e';
    }
  }

  Future<void> refreshNatPMP() async {
    final client = api;
    if (client == null || demo) return;
    try {
      natpmp = await client.natpmpStatus();
      settings.natpmp = natpmp['enabled'] == true;
      settings.natpmpGateway = '${natpmp['gateway'] ?? ''}';
    } catch (e) {
      error = '$e';
    }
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

  Future<void> refreshHosts({String? q}) async {
    if (q != null) hostQuery = q;
    if (demo) {
      notifyListeners();
      return;
    }
    final client = api;
    if (client == null) return;
    try {
      hosts = await client.addressbook();
      error = null;
    } catch (e) {
      error = '$e';
    }
    notifyListeners();
  }

  void filterHosts(String q) {
    hostQuery = q;
    notifyListeners();
  }

  Future<void> refreshBrowsers() async {
    if (demo) return;
    final client = api;
    if (client == null) return;
    browsers = await client.browsers();
    customBrowsers = await client.customBrowsers();
    notifyListeners();
  }

  String get selectedBrowserId {
    final saved = settings.browserId.trim();
    if (saved.isNotEmpty) {
      for (final browser in browsers) {
        if (browser.id == saved) return saved;
      }
    }
    if (browsers.isNotEmpty) return browsers.first.id;
    return saved;
  }

  Future<void> selectBrowser(String id) async {
    final next = id.trim();
    if (next.isEmpty) return;
    settings.browserId = next;
    notifyListeners();
    await persistSettings();
  }

  Future<void> saveCustomBrowser(CustomBrowser browser) async {
    if (demo) {
      final id = browser.id.isNotEmpty
          ? browser.id
          : 'custom-${browser.name.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-')}';
      final saved = CustomBrowser(
        id: id,
        name: browser.name,
        kind: browser.kind,
        path: browser.path,
        flatpak: browser.flatpak,
        extraArgs: browser.extraArgs,
      );
      customBrowsers = [
        for (final item in customBrowsers)
          if (item.id != id) item,
        saved,
      ];
      browsers = [
        for (final item in browsers)
          if (item.id != id) item,
        BrowserInfo(
          id: id,
          name: saved.name,
          kind: saved.kind,
          source: 'custom',
          path: saved.path,
          flatpak: saved.flatpak,
        ),
      ];
      notifyListeners();
      return;
    }
    await run((api) => api.saveCustomBrowser(browser));
  }

  Future<void> removeCustomBrowser(String id) async {
    if (demo) {
      customBrowsers = [
        for (final item in customBrowsers)
          if (item.id != id) item,
      ];
      browsers = [
        for (final item in browsers)
          if (item.id != id) item,
      ];
      notifyListeners();
      return;
    }
    await run((api) => api.removeCustomBrowser(id));
  }

  Future<void> refreshLogs({String level = '', String q = ''}) async {
    final client = api;
    if (client == null) return;
    if (_refreshingLogs) return;
    _refreshingLogs = true;
    try {
      logs = await client.logs(level: level, q: q);
      notifyListeners();
    } finally {
      _refreshingLogs = false;
    }
  }

  Future<void> refreshMetricsPage() async {
    final client = api;
    if (client == null || demo) return;
    try {
      metrics = await client.metrics();
    } catch (_) {
      metrics = MetricsSnapshot.unavailable(
        'Router metrics could not be read.',
      );
    }
    try {
      peerQuality = await client.peerQuality();
    } catch (_) {
      peerQuality = PeerQualitySnapshot(
        summary: metrics.peerQuality.available
            ? metrics.peerQuality
            : PeerQualitySummary(reason: 'Peer quality could not be read.'),
      );
    }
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
          destination: 'NEWBASE64DESTINATION',
          localUrl: 'http://127.0.0.1:18091/',
          proxyPort: body['proxyPort'] is int ? body['proxyPort'] as int : 0,
          rewriteOrigin: body['rewriteOrigin'] != false,
        ),
      ];
      demoFiles['$slug:index.html'] = '<h1>$name</h1>';
      demoStats[slug] = {'hits': 0, 'bytes': 0, 'recent': []};
      notifyListeners();
      return;
    }
    await run((api) async {
      await api.createEepsite(body);
    });
  }

  Future<void> setEepsiteRewriteOrigin(String id, bool rewriteOrigin) async {
    if (demo) {
      for (final site in eepsites) {
        if (site.id == id) site.rewriteOrigin = rewriteOrigin;
      }
      notifyListeners();
      return;
    }
    await run((api) async {
      await api.updateEepsite({'id': id, 'rewriteOrigin': rewriteOrigin});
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
        DestKey(
          name: file,
          b32: 'cccccccccccccccccccccccccccccccccccccccccccccccccccc.b32.i2p',
          destination: 'NEWKEYDEST',
        ),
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

  Future<void> addHost(String host, String destination) async {
    final name = host.trim();
    final dest = destination.trim();
    if (name.isEmpty || dest.isEmpty) return;
    if (demo) {
      hosts = [
        ...hosts.where((e) => e.host != name),
        AddressEntry(host: name, destination: dest, source: 'local'),
      ];
      notifyListeners();
      return;
    }
    await run((api) => api.addHost(name, dest));
  }

  List<String> get subscriptionUrls {
    return status.config.addressbookSubscriptions
        .split(',')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
  }

  Future<void> saveSubscriptionList(List<String> urls) async {
    final cleaned = [
      for (final url in urls)
        if (url.trim().isNotEmpty) url.trim(),
    ];
    status.config.addressbookSubscriptions = cleaned.join(',');
    if (demo) {
      notifyListeners();
      return;
    }
    await run(
      (api) =>
          api.saveSubscriptions(status.config.addressbookDefaultUrl, cleaned),
    );
  }

  Future<int> clearStalePeerProfiles() async {
    if (demo) {
      final kept = [
        for (final peer in peerQuality.peers)
          if (!peer.stale) peer,
      ];
      final removed = peerQuality.peers.length - kept.length;
      peerQuality = PeerQualitySnapshot(
        summary: PeerQualitySummary(
          available: true,
          reason: kept.isEmpty
              ? 'Peer profiles appear after i2pd builds tunnels and writes peerProfiles/.'
              : '',
          score: peerQuality.summary.score,
          rating: peerQuality.summary.rating,
          profiledPeers: kept.length,
          activeSessions: peerQuality.summary.activeSessions,
          goodCount: kept.where((p) => p.tier == 'good').length,
          fairCount: kept.where((p) => p.tier == 'fair').length,
          poorCount: kept.where((p) => p.tier == 'poor').length,
          unreachableCount: kept.where((p) => p.tier == 'unreachable').length,
          tunnelAgreed: peerQuality.summary.tunnelAgreed,
          tunnelDeclined: peerQuality.summary.tunnelDeclined,
          tunnelNonReplied: peerQuality.summary.tunnelNonReplied,
          tunnelAcceptanceRate: peerQuality.summary.tunnelAcceptanceRate,
          staleProfiles: 0,
          returnedPeers: kept.length,
        ),
        peers: kept,
      );
      notifyListeners();
      return removed;
    }
    final client = api;
    if (client == null) return 0;
    final removed = await client.clearStalePeerProfiles();
    await refreshStatus();
    return removed;
  }

  Future<void> refreshPeerQuality() async {
    if (demo) {
      notifyListeners();
      return;
    }
    await refreshMetricsPage();
  }

  Future<void> clearLogBuffer() async {
    if (demo) {
      logs = [];
      notifyListeners();
      return;
    }
    await run((api) => api.clearLogs());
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

  Future<void> setTheme(ThemeMode mode) async {
    themeMode = mode;
    settings.themeMode = switch (mode) {
      ThemeMode.light => 'light',
      ThemeMode.dark => 'dark',
      ThemeMode.system => 'system',
    };
    notifyListeners();
    await persistSettings();
  }

  Future<void> setAccent(String value) async {
    accent = value;
    settings.accent = value;
    notifyListeners();
    await persistSettings();
  }

  Future<void> setEphemeralBrowser(bool value) async {
    ephemeralBrowser = value;
    settings.ephemeralBrowser = value;
    notifyListeners();
    await persistSettings();
  }

  Future<void> persistSettings() async {
    final client = api;
    if (client == null || demo) return;
    try {
      await client.saveDesktopSettings(settings);
    } catch (e) {
      error = '$e';
      notifyListeners();
    }
  }

  Future<String> applyTunnelPreset(Map<String, dynamic> preset) async {
    final raw = preset['tunnel'];
    final tunnel = raw is Map
        ? Map<String, dynamic>.from(raw)
        : <String, dynamic>{};
    if (demo) {
      if (tunnel.isEmpty) {
        final next = !status.config.sam.enabled;
        status.config.sam.enabled = next;
        notifyListeners();
        return next ? 'Enabled SAM' : 'Disabled SAM';
      }
      final name = '${tunnel['name'] ?? ''}';
      final index = tunnels.indexWhere((t) => t.name == name);
      if (index < 0) {
        final entry = TunnelEntry.fromJson(tunnel);
        entry.enabled = true;
        tunnels = [...tunnels, entry];
        notifyListeners();
        return 'Enabled $name';
      }
      final next = !tunnels[index].enabled;
      tunnels[index].enabled = next;
      tunnels = [...tunnels];
      notifyListeners();
      return next ? 'Enabled $name' : 'Disabled $name';
    }
    final client = api;
    if (client == null) return 'Backend is not connected';
    try {
      final msg = await client.applyTunnelPreset('${preset['id']}');
      error = null;
      await refreshTunnels();
      await refreshKeys();
      return msg;
    } catch (e) {
      error = '$e';
      notifyListeners();
      return 'Could not apply tunnel: $e';
    }
  }

  Future<String> saveTunnel(
    TunnelEntry entry, {
    String originalName = '',
  }) async {
    final name = entry.name.trim();
    if (demo) {
      final lookup = originalName.isEmpty ? name : originalName;
      final renamed = originalName.isNotEmpty && originalName != name;
      if (renamed) {
        tunnels = [
          for (final tunnel in tunnels)
            if (tunnel.name != originalName) tunnel,
          entry,
        ];
      } else {
        final index = tunnels.indexWhere((t) => t.name == lookup);
        if (index >= 0) {
          tunnels[index] = entry;
          tunnels = [...tunnels];
        } else {
          tunnels = [...tunnels, entry];
        }
      }
      notifyListeners();
      return 'Saved $name';
    }
    final client = api;
    if (client == null) return 'Backend is not connected';
    try {
      final exists = tunnels.any(
        (t) => t.name == (originalName.isEmpty ? name : originalName),
      );
      if (originalName.isNotEmpty && originalName != name && exists) {
        await client.deleteTunnel(originalName);
        await client.addTunnel(entry);
      } else if (exists) {
        await client.updateTunnel(entry);
      } else {
        await client.addTunnel(entry);
      }
      error = null;
      await refreshTunnels();
      await refreshKeys();
      return 'Saved $name';
    } catch (e) {
      error = '$e';
      notifyListeners();
      return 'Could not save tunnel: $e';
    }
  }

  Future<String> deleteTunnelNamed(String name) async {
    if (demo) {
      tunnels = tunnels.where((t) => t.name != name).toList();
      notifyListeners();
      return 'Deleted $name';
    }
    final client = api;
    if (client == null) return 'Backend is not connected';
    try {
      await client.deleteTunnel(name);
      error = null;
      await refreshTunnels();
      return 'Deleted $name';
    } catch (e) {
      error = '$e';
      notifyListeners();
      return 'Could not delete tunnel: $e';
    }
  }

  Future<void> reloadTunnelInspector() async {
    if (demo) {
      notifyListeners();
      return;
    }
    await refreshTunnels();
    await refreshKeys();
  }

  String resolveTunnelB32(TunnelEntry tunnel) {
    if (tunnel.b32.trim().isNotEmpty) return tunnel.b32.trim();
    final dest = tunnel.destination.trim();
    if (dest.toLowerCase().endsWith('.b32.i2p')) return dest;
    final keyName = tunnel.keys.trim();
    if (keyName.isEmpty) return '';
    final base = keyName.split('/').last;
    for (final key in keys) {
      if (key.name == keyName || key.name == base) {
        return key.b32.trim();
      }
    }
    return '';
  }

  Future<String> setTunnelEnabled(TunnelEntry tunnel, bool enabled) async {
    if (demo) {
      final index = tunnels.indexWhere((t) => t.name == tunnel.name);
      if (index >= 0) {
        tunnels[index].enabled = enabled;
        tunnels = [...tunnels];
        notifyListeners();
      }
      return enabled ? 'Enabled ${tunnel.name}' : 'Disabled ${tunnel.name}';
    }
    final client = api;
    if (client == null) return 'Backend is not connected';
    tunnel.enabled = enabled;
    try {
      final msg = await client.applyTunnelState(tunnel);
      error = null;
      await refreshTunnels();
      await refreshKeys();
      return msg;
    } catch (e) {
      error = '$e';
      notifyListeners();
      return 'Could not apply tunnel: $e';
    }
  }

  Future<String?> saveRouterConfig(AppRouterConfig cfg) async {
    if (demo) {
      status.config.copyFrom(cfg);
      error = null;
      notifyListeners();
      return null;
    }
    final client = api;
    if (client == null) return 'Backend is not connected';
    try {
      final saved = await client.putConfig(cfg);
      status.config.copyFrom(saved);
      error = null;
      notifyListeners();
      return null;
    } catch (e) {
      error = '$e';
      notifyListeners();
      return '$e';
    }
  }

  Future<String> applyPerfPreset(String id) async {
    if (demo) {
      Map<String, dynamic>? preset;
      for (final item in perfPresets) {
        if (item['id'] == id) preset = item;
      }
      if (preset != null) {
        status.config.bandwidth =
            '${preset['bandwidth'] ?? status.config.bandwidth}';
        status.config.share =
            int.tryParse('${preset['share'] ?? status.config.share}') ??
            status.config.share;
        status.config.notransit = preset['notransit'] == true;
        status.config.floodfill = preset['floodfill'] == true;
        notifyListeners();
        return 'Applied ${preset['name'] ?? id}';
      }
      return 'Preset not found';
    }
    final client = api;
    if (client == null) return 'Backend is not connected';
    try {
      final json = await client.applyPerfPreset(id);
      final raw = json['config'];
      if (raw is Map) {
        status.config.copyFrom(
          AppRouterConfig.fromJson(Map<String, dynamic>.from(raw)),
        );
      }
      error = null;
      notifyListeners();
      return '${json['message'] ?? 'Applied'}';
    } catch (e) {
      error = '$e';
      notifyListeners();
      return 'Could not apply preset: $e';
    }
  }

  Future<Map<String, dynamic>> siteTree(String id) async {
    if (demo) {
      final kids = demoFiles.keys.where((k) => k.startsWith('$id:')).map((k) {
        final path = k.substring(id.length + 1);
        return {'name': path.split('/').last, 'path': path, 'dir': false};
      }).toList();
      return {'name': id, 'path': '', 'dir': true, 'children': kids};
    }
    return api!.eepsiteTree(id);
  }

  Future<Map<String, dynamic>> siteStats(String id) async {
    if (demo) {
      return demoStats[id] ??
          {
            'hits': 0,
            'bytes': 0,
            'recent': [],
            'requestsPerMin': 0,
            'requests24h': 0,
            'bytes24h': 0,
            'errors24h': 0,
            'sparkline': List<int>.filled(12, 0),
            'chart6h': [],
          };
    }
    return api!.eepsiteStats(id);
  }

  Future<Map<String, dynamic>> eepsiteLive({String id = ''}) async {
    if (demo) {
      final site = eepsites.cast<Eepsite?>().firstWhere(
        (s) => s?.id == id,
        orElse: () => eepsites.isEmpty ? null : eepsites.first,
      );
      final stats = await siteStats(site?.id ?? id);
      return {
        'sites': [
          for (final s in eepsites)
            {
              'id': s.id,
              'requestsPerMin': s.requestsPerMin,
              'sparkline': s.sparkline,
              'health': s.health,
            },
        ],
        'stats': stats,
        'health': {
          'name': site?.tunnel.isNotEmpty == true
              ? site!.tunnel
              : 'eepsite-${site?.slug ?? id}',
          'status': site?.health.isNotEmpty == true
              ? site!.health
              : (site?.running == true ? 'built' : 'stopped'),
          'inboundLength': int.tryParse(site?.inboundLength ?? '3') ?? 3,
          'inboundQuantity': int.tryParse(site?.inboundQuantity ?? '5') ?? 5,
          'outboundLength': int.tryParse(site?.outboundLength ?? '3') ?? 3,
          'outboundQuantity': int.tryParse(site?.outboundQuantity ?? '5') ?? 5,
          'activeInbound': site?.running == true ? 5 : 0,
          'activeOutbound': site?.running == true ? 5 : 0,
          'activeTunnels': site?.running == true ? 10 : 0,
          'leaseSet': site?.running == true ? 'published' : 'unpublished',
          'localServer': '127.0.0.1:${site?.localPort ?? 0}',
          'signatureType': 'EdDSA-SHA512-Ed25519 (7)',
        },
        'vanity': {
          'host': site?.vanityHost ?? '',
          'resolved': (site?.vanityHost ?? '').isNotEmpty,
          'match': site?.vanityHost == 'fieldnotes.i2p',
          'detail': site?.vanityHost == 'fieldnotes.i2p'
              ? 'addressbook resolves this hostname to the site destination'
              : 'hostname is not registered yet',
        },
        'totals': {
          'running': eepsites.where((s) => s.running).length,
          'stopped': eepsites.where((s) => !s.running).length,
          'requestsPerMin': eepsites.fold<double>(
            0,
            (n, s) => n + s.requestsPerMin,
          ),
          'servedPerSec': 184 * 1024,
          'builtTunnels': eepsites.where((s) => s.health == 'built').length,
          'sitesFolder': '~/.local/share/why2p/eepsites',
        },
        'sitesFolder': '~/.local/share/why2p/eepsites',
      };
    }
    return api!.eepsiteLive(id: id);
  }

  Future<void> updateEepsiteSettings(Map<String, dynamic> body) async {
    if (demo) {
      final id = '${body['id']}';
      for (final site in eepsites) {
        if (site.id != id) continue;
        if (body['rewriteOrigin'] is bool) {
          site.rewriteOrigin = body['rewriteOrigin'] as bool;
        }
        if (body['directoryListing'] is bool) {
          site.directoryListing = body['directoryListing'] as bool;
        }
        if (body['custom404'] is String) {
          site.custom404 = body['custom404'] as String;
        }
        if (body['readOnly'] is bool) site.readOnly = body['readOnly'] as bool;
        if (body['rateLimit'] is int) site.rateLimit = body['rateLimit'] as int;
        if (body['securityHeaders'] is bool) {
          site.securityHeaders = body['securityHeaders'] as bool;
        }
        if (body['vanityHost'] is String) {
          site.vanityHost = body['vanityHost'] as String;
        }
        if (body['inboundLength'] is String) {
          site.inboundLength = body['inboundLength'] as String;
        }
        if (body['outboundLength'] is String) {
          site.outboundLength = body['outboundLength'] as String;
        }
        if (body['inboundQuantity'] is String) {
          site.inboundQuantity = body['inboundQuantity'] as String;
        }
        if (body['outboundQuantity'] is String) {
          site.outboundQuantity = body['outboundQuantity'] as String;
        }
      }
      notifyListeners();
      return;
    }
    await run((api) async {
      await api.updateEepsite(body);
    });
  }

  Future<void> rebuildEepsite(String id) async {
    if (demo) {
      for (final site in eepsites) {
        if (site.id == id) {
          site.running = true;
          site.health = 'built';
        }
      }
      notifyListeners();
      return;
    }
    await run((api) => api.rebuildEepsite(id));
  }

  Future<Map<String, dynamic>> checkEepsiteVanity(
    String id, {
    String host = '',
  }) async {
    if (demo) {
      final live = await eepsiteLive(id: id);
      return Map<String, dynamic>.from(live['vanity'] as Map? ?? {});
    }
    return api!.eepsiteVanity(id, host: host);
  }

  Future<void> clearEepsiteLogs(String id) async {
    if (demo) {
      demoStats[id] = {
        'hits': 0,
        'bytes': 0,
        'recent': [],
        'sparkline': List<int>.filled(12, 0),
      };
      notifyListeners();
      return;
    }
    await run((api) => api.clearEepsiteLogs(id));
  }

  Future<void> backupKey(String name, String path) async {
    if (demo) return;
    await run((api) async {
      await api.backupKey(name, path);
    });
  }

  Future<void> studioAction(Map<String, dynamic> body) async {
    if (demo) {
      final id = '${body['id']}';
      final action = '${body['action']}';
      final path = '${body['path'] ?? ''}';
      if (action == 'write') {
        demoFiles['$id:$path'] = '${body['to'] ?? ''}';
      } else if (action == 'delete') {
        demoFiles.remove('$id:$path');
      } else if (action == 'rename') {
        final text = demoFiles.remove('$id:$path');
        if (text != null) demoFiles['$id:${body['to']}'] = text;
      } else if (action == 'mkdir' || action == 'import') {
        demoFiles['$id:$path'] = demoFiles['$id:$path'] ?? '';
      }
      notifyListeners();
      return;
    }
    await run((api) => api.studioAction(body));
  }

  Future<Map<String, dynamic>> domainHelper({
    String host = '',
    String destination = '',
    String key = '',
  }) async {
    if (demo) {
      final cleanHost = host.endsWith('.i2p') || host.isEmpty
          ? host
          : '$host.i2p';
      return {
        'host': cleanHost,
        'payload': '$cleanHost=$destination',
        'reg': 'http://reg.i2p/',
        'stats': 'http://stats.i2p/',
        'helper': 'Submit this line on reg.i2p or stats.i2p to register a human-readable hostname.',
      };
    }
    return api!.domainHelper(host: host, destination: destination, key: key);
  }

  Future<void> addDirectoryHost(
    DirectorySite site, {
    String destination = '',
  }) async {
    if (hosts.any((e) => e.host == site.host)) return;
    var dest = destination.trim();
    if (dest.isEmpty) {
      for (final entry in hosts) {
        if (entry.host == site.host) dest = entry.destination;
      }
    }
    if (demo) {
      hosts = [
        ...hosts,
        AddressEntry(
          host: site.host,
          destination: dest.isEmpty ? 'DIR${site.host}' : dest,
          source: 'local',
        ),
      ];
      notifyListeners();
      return;
    }
    if (dest.isEmpty) {
      throw Exception(
        'Destination for ${site.host} is not in the local addressbook yet.',
      );
    }
    await run((api) => api.addHost(site.host, dest));
  }

  Future<void> setNatPMP(bool enabled, String gateway) async {
    settings.natpmp = enabled;
    settings.natpmpGateway = gateway;
    natpmp = {
      ...natpmp,
      'enabled': enabled,
      'gateway': gateway,
      if (!enabled) 'error': '',
      if (!enabled) 'running': false,
    };
    notifyListeners();
    if (demo) return;
    await persistSettings();
    await refreshNatPMP();
    notifyListeners();
  }

  Future<void> syncNatPMP(String gateway) async {
    if (demo) {
      final used = gateway.trim().isEmpty ? '10.2.0.1' : gateway.trim();
      settings.natpmp = true;
      settings.natpmpGateway = gateway.trim();
      natpmp = {
        'enabled': true,
        'gateway': gateway.trim(),
        'gatewayUsed': used,
        'externalIp': '203.0.113.8',
        'tcpPort': 18888,
        'udpPort': 18888,
        'error': '',
        'lastSync': DateTime.now().toIso8601String(),
      };
      status.config.host = '203.0.113.8';
      status.config.port = '18888';
      status.config.nat = true;
      notifyListeners();
      return;
    }
    final client = api;
    if (client == null) return;
    natpmp = await client.syncNatPMP(gateway);
    settings.natpmp = natpmp['enabled'] == true;
    final ip = '${natpmp['externalIp'] ?? ''}';
    if (ip.isNotEmpty) status.config.host = ip;
    final tcp = int.tryParse('${natpmp['tcpPort'] ?? ''}') ?? 0;
    if (tcp > 0) {
      status.config.port = '$tcp';
      status.config.nat = true;
    }
    notifyListeners();
  }

  Future<String> addTorrentMagnet(String magnet) async {
    final value = magnet.trim();
    if (value.isEmpty) return 'Magnet is empty';
    if (demo) {
      torrents = [
        ...torrents,
        {
          'id': 'mag${torrents.length}',
          'name': 'Magnet',
          'size': 0,
          'progress': 0,
          'downSpeed': 0,
          'upSpeed': 0,
          'peers': 0,
          'tracker': 'tracker2.postman.i2p',
          'state': 'checking',
        },
      ];
      notifyListeners();
      return 'Added magnet';
    }
    await api!.addMagnet(value);
    await refreshTorrents();
    notifyListeners();
    return 'Added magnet';
  }

  Future<String> addTorrentFile(String path) async {
    if (path.trim().isEmpty) return 'Choose a .torrent file';
    if (demo) return 'Demo mode does not read torrent files';
    await api!.addTorrentPath(path.trim());
    await refreshTorrents();
    notifyListeners();
    return 'Added torrent';
  }

  Future<String> addTorrentBytes(
    List<int> bytes, {
    String name = 'upload.torrent',
  }) async {
    if (bytes.isEmpty) return 'Choose a .torrent file';
    if (demo) return 'Demo mode does not read torrent files';
    await api!.addTorrentBytes(bytes, name: name);
    await refreshTorrents();
    notifyListeners();
    return 'Added torrent';
  }

  Future<String> createI2PTorrent(String path) async {
    if (path.trim().isEmpty) return 'Choose a file or folder';
    if (demo) {
      torrents = [
        ...torrents,
        {
          'id': 'seed${torrents.length}',
          'name': path.trim().split('/').last,
          'size': 0,
          'progress': 100,
          'downSpeed': 0,
          'upSpeed': 0,
          'peers': 0,
          'tracker': 'tracker2.postman.i2p',
          'state': 'seeding',
        },
      ];
      notifyListeners();
      return 'Created torrent';
    }
    await api!.createTorrent({
      'path': path.trim(),
      'start': true,
      'trackers': [
        'http://tracker2.postman.i2p/announce.php',
        'http://w7tpbzncbcocrqtwwm3nezhnnsw4ozadvi2hmvzdhrqzfxfum7wa.b32.i2p/a',
      ],
    });
    await refreshTorrents();
    notifyListeners();
    return 'Created torrent';
  }

  bool torrentExpanded(String id) => expandedTorrentIds.contains(id);

  void setTorrentExpanded(String id, bool expanded) {
    if (expanded) {
      expandedTorrentIds.add(id);
    } else {
      expandedTorrentIds.remove(id);
    }
    notifyListeners();
  }

  Future<void> setTorrentState(String id, String state) async {
    if (demo) {
      torrents = [
        for (final item in torrents)
          if (item['id'] == id) {...item, 'state': state} else item,
      ];
      notifyListeners();
      return;
    }
    if (state == 'paused') {
      await api!.torrentPause(id);
    } else {
      await api!.torrentResume(id);
    }
    await refreshTorrents();
    notifyListeners();
  }

  Future<void> removeTorrent(String id, {bool deleteFiles = false}) async {
    if (demo) {
      torrents = [
        for (final item in torrents)
          if (item['id'] != id) item,
      ];
      torrentDetails.remove(id);
      if (selectedTorrentId == id) {
        selectedTorrentId = torrents.isEmpty ? '' : '${torrents.first['id']}';
      }
      notifyListeners();
      return;
    }
    await api!.torrentRemove(id, deleteFiles: deleteFiles);
    await refreshTorrents();
    notifyListeners();
  }

  String get torrentsLayout {
    final value = settings.torrentsLayout.trim();
    if (value == 'side' || value == 'rail') return value;
    return 'classic';
  }

  Future<void> setTorrentsLayout(String layout) async {
    settings.torrentsLayout = switch (layout) {
      'side' => 'side',
      'rail' => 'rail',
      _ => 'classic',
    };
    notifyListeners();
    await persistSettings();
  }

  void selectTorrent(String id) {
    selectedTorrentId = id;
    notifyListeners();
    refreshTorrentDetail(id);
  }

  Map<String, dynamic> torrentDetail(String id) =>
      torrentDetails[id] ?? const <String, dynamic>{};

  Future<void> refreshTorrentDetail(String id) async {
    if (id.isEmpty) return;
    if (_refreshingTorrentDetail) {
      _pendingTorrentDetailId = id;
      return;
    }
    _refreshingTorrentDetail = true;
    try {
      if (demo) {
        final item = torrentById(id);
        if (item != null) {
          torrentDetails[id] = torrentDetails[id] ?? demoTorrentDetail(item);
        }
        notifyListeners();
        return;
      }
      torrentDetails[id] = await api!.torrentDetail(id);
      notifyListeners();
    } catch (e) {
      error = '$e';
    } finally {
      _refreshingTorrentDetail = false;
      final pending = _pendingTorrentDetailId;
      _pendingTorrentDetailId = '';
      if (pending.isNotEmpty && pending != id) {
        unawaited(refreshTorrentDetail(pending));
      }
    }
  }

  Future<void> recheckTorrent(String id) async {
    if (demo) {
      torrents = [
        for (final item in torrents)
          if (item['id'] == id) {...item, 'state': 'checking'} else item,
      ];
      notifyListeners();
      return;
    }
    try {
      await api!.torrentRecheck(id);
      await refreshTorrents();
    } catch (e) {
      error = '$e';
      notifyListeners();
    }
  }

  Future<void> reannounceTorrent(String id) async {
    if (demo) return;
    await api!.torrentReannounce(id);
    await refreshTorrentDetail(id);
  }

  Future<void> setTorrentFilePriority(
    String id,
    int index,
    String priority,
  ) async {
    if (demo) {
      final detail = Map<String, dynamic>.from(torrentDetail(id));
      final files = [
        for (final file in (detail['files'] as List? ?? []))
          if (file is Map) Map<String, dynamic>.from(file),
      ];
      for (final file in files) {
        if ((file['index'] as num?)?.toInt() == index) {
          file['priority'] = priority;
        }
      }
      detail['files'] = files;
      torrentDetails[id] = detail;
      notifyListeners();
      return;
    }
    final json = await api!.setTorrentFilePriority(id, index, priority);
    final detail = Map<String, dynamic>.from(torrentDetail(id));
    detail['files'] = json['files'];
    torrentDetails[id] = detail;
    notifyListeners();
  }

  Future<void> addTorrentTracker(String id, String url) async {
    if (demo) {
      final detail = Map<String, dynamic>.from(torrentDetail(id));
      final trackers = [
        for (final tracker in (detail['trackers'] as List? ?? []))
          if (tracker is Map) Map<String, dynamic>.from(tracker),
        {'url': url, 'status': 'working', 'peers': 0, 'nextAnnounce': 60},
      ];
      detail['trackers'] = trackers;
      torrentDetails[id] = detail;
      notifyListeners();
      return;
    }
    await api!.addTorrentTracker(id, url);
    await refreshTorrentDetail(id);
  }

  Future<void> removeTorrentTracker(String id, String url) async {
    if (demo) {
      final detail = Map<String, dynamic>.from(torrentDetail(id));
      detail['trackers'] = [
        for (final tracker in (detail['trackers'] as List? ?? []))
          if (tracker is Map && '${tracker['url']}' != url)
            Map<String, dynamic>.from(tracker),
      ];
      torrentDetails[id] = detail;
      notifyListeners();
      return;
    }
    await api!.removeTorrentTracker(id, url);
    await refreshTorrentDetail(id);
  }

  Future<void> setTorrentCategory(String id, String category) async {
    if (demo) {
      torrents = [
        for (final item in torrents)
          if (item['id'] == id) {...item, 'category': category} else item,
      ];
      notifyListeners();
      return;
    }
    await api!.setTorrentCategory(id, category);
    await refreshTorrents();
  }

  Future<void> setGlobalTorrentLimits(Map<String, dynamic> body) async {
    if (demo) {
      torrentLimits = {...torrentLimits, ...body};
      torrentSession = {...torrentSession, 'limits': torrentLimits};
      notifyListeners();
      return;
    }
    final json = await api!.setTorrentLimits(body);
    if (json['limits'] is Map) {
      torrentLimits = Map<String, dynamic>.from(json['limits'] as Map);
    }
    await refreshTorrents();
    notifyListeners();
  }

  Future<void> setPerTorrentLimits(
    String id, {
    int? downLimit,
    int? upLimit,
    double? seedRatio,
    bool? sequential,
  }) async {
    if (demo) {
      torrents = [
        for (final item in torrents)
          if (item['id'] == id)
            {
              ...item,
              'downLimit': ?downLimit,
              'upLimit': ?upLimit,
              'seedRatio': ?seedRatio,
              'sequential': ?sequential,
            }
          else
            item,
      ];
      notifyListeners();
      return;
    }
    await api!.setTorrentLimits({
      'id': id,
      'downLimit': ?downLimit,
      'upLimit': ?upLimit,
      'seedRatio': ?seedRatio,
      'sequential': ?sequential,
    });
    await refreshTorrents();
  }

  Map<String, dynamic>? torrentById(String id) {
    for (final item in torrents) {
      if ('${item['id']}' == id) return item;
    }
    return null;
  }

  String torrentName(Map<String, dynamic> item) =>
      '${item['name'] ?? item['id'] ?? ''}';

  String torrentInfoHash(Map<String, dynamic> item) =>
      '${item['infoHash'] ?? ''}'.trim();

  String torrentMagnet(Map<String, dynamic> item) {
    final existing = '${item['magnet'] ?? ''}'.trim();
    if (existing.startsWith('magnet:?')) return existing;
    final hash = torrentInfoHash(item);
    if (hash.isEmpty) return '';
    final name = torrentName(item);
    final tracker = '${item['tracker'] ?? ''}'.trim();
    final params = <String, String>{
      'xt': 'urn:btih:$hash',
      if (name.isNotEmpty) 'dn': name,
      if (tracker.isNotEmpty)
        'tr': tracker.contains('://')
            ? tracker
            : 'http://$tracker/announce.php',
    };
    return 'magnet:?${params.entries.map((e) => '${Uri.encodeQueryComponent(e.key)}=${Uri.encodeQueryComponent(e.value)}').join('&')}';
  }

  bool torrentMetainfoAvailable(Map<String, dynamic> item) {
    if (item['metainfoAvailable'] == true) return true;
    if (item['metainfoAvailable'] == false) return false;
    return torrentInfoHash(item).isNotEmpty;
  }

  Future<String> copyTorrentValue(String label, String value) async {
    if (value.trim().isEmpty) return '$label is not available';
    return 'Copied $label';
  }

  Future<String?> pickTorrentExportPath(String fileName) async {
    if (demo) return null;
    try {
      final picked = await api!.pickTorrentPath(kind: 'save', name: fileName);
      final path = '${picked['path'] ?? ''}'.trim();
      if (path.isEmpty) return null;
      return path;
    } catch (_) {
      return null;
    }
  }

  Future<String> exportTorrentFile(String id, String path) async {
    final item = torrentById(id);
    if (item == null) return 'Torrent not found';
    if (!torrentMetainfoAvailable(item)) {
      return 'Torrent metadata is not available yet';
    }
    final dest = path.trim();
    if (dest.isEmpty) return 'Choose a path to export the .torrent file';
    if (demo) {
      return 'Exported ${dest.split('/').last}';
    }
    await api!.exportTorrent(id, dest);
    return 'Exported ${dest.split('/').last}';
  }

  Future<void> setTorrentDownloadDir(String path) async {
    if (path.trim().isEmpty) return;
    torrentDownloadDir = path.trim();
    notifyListeners();
    if (demo) return;
    await api!.setTorrentFolder(path.trim());
    await refreshTorrents();
    notifyListeners();
  }

  Future<void> openTorrent(String id) async {
    if (demo) return;
    await api!.openTorrent(id);
  }

  Future<void> enableSam() async {
    if (demo) {
      samEnabled = true;
      notifyListeners();
      return;
    }
    try {
      final json = await api!.enableSam();
      samEnabled = json['enabled'] == true;
      samReady = json['ready'] == true;
      samAddress = '${json['address'] ?? samAddress}';
      httpProxyAddress = '${json['proxy'] ?? httpProxyAddress}';
      error = null;
    } catch (e) {
      samEnabled = false;
      error = '$e';
    }
    notifyListeners();
  }

  Future<String> applyQBittorrent() async {
    if (demo) return 'qBittorrent is not installed in this demo';
    await api!.applyQBittorrent();
    return 'Applied qBittorrent I2P-only config';
  }

  Future<void> launchTorrentClient(String id) async {
    if (demo) return;
    await api!.launchTorrentClient(id);
  }

  Future<void> shutdown() async {
    _quitting = true;
    _poll?.cancel();
    _updatePoll?.cancel();
    api?.close();
    if (!webMode) {
      await _launcher.stop();
    }
  }

  @override
  void dispose() {
    _quitting = true;
    _poll?.cancel();
    _updatePoll?.cancel();
    api?.close();
    super.dispose();
  }
}

Map<String, dynamic> _demoFieldNotesStats() {
  final chart = <Map<String, dynamic>>[];
  for (var i = 0; i < 72; i++) {
    final hour = 12 + (i * 5) ~/ 60;
    final minute = (i * 5) % 60;
    chart.add({
      't': i,
      'label':
          '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}',
      'requests': 8 + (i % 7) + (i > 50 ? i - 50 : 0),
      'bytes': 12000 + i * 400,
      'errors': i % 17 == 0 ? 1 : 0,
    });
  }
  return {
    'hits': 8412,
    'bytes': 212 * 1024 * 1024,
    'requestsPerMin': 14.2,
    'requests24h': 8412,
    'bytes24h': 212 * 1024 * 1024,
    'errors24h': 151,
    'errorRate': 0.018,
    'servedPerSec': 184 * 1024,
    'sparkline': [2, 3, 2, 4, 5, 4, 6, 7, 6, 8, 9, 11],
    'chart6h': chart,
    'recent': [
      {
        'time': '2026-12-23T18:33:41Z',
        'method': 'GET',
        'path': '/',
        'status': 200,
        'bytes': 4200,
        'durationMs': 38,
      },
      {
        'time': '2026-12-23T18:33:41Z',
        'method': 'GET',
        'path': '/style.css',
        'status': 200,
        'bytes': 2300,
        'durationMs': 21,
      },
      {
        'time': '2026-12-23T18:33:42Z',
        'method': 'GET',
        'path': '/img/ridge-sunrise.webp',
        'status': 200,
        'bytes': 184000,
        'durationMs': 612,
      },
      {
        'time': '2026-12-23T18:33:47Z',
        'method': 'GET',
        'path': '/posts/winter-trails.html',
        'status': 200,
        'bytes': 6800,
        'durationMs': 44,
      },
      {
        'time': '2026-12-23T18:33:52Z',
        'method': 'GET',
        'path': '/feed.xml',
        'status': 304,
        'bytes': 0,
        'durationMs': 9,
      },
      {
        'time': '2026-12-23T18:34:03Z',
        'method': 'GET',
        'path': '/posts/old-cabin.html',
        'status': 404,
        'bytes': 1200,
        'durationMs': 12,
      },
      {
        'time': '2026-12-23T18:34:10Z',
        'method': 'GET',
        'path': '/.env',
        'status': 404,
        'bytes': 1200,
        'durationMs': 8,
      },
      {
        'time': '2026-12-23T18:34:18Z',
        'method': 'GET',
        'path': '/about.html',
        'status': 200,
        'bytes': 3400,
        'durationMs': 27,
      },
    ],
  };
}
