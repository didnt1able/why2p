class RouterStats {
  RouterStats({
    this.version = '',
    this.ready = false,
    this.netStatusText = 'Offline',
    this.uptimeMs = 0,
    this.inboundBps = 0,
    this.outboundBps = 0,
    this.knownPeers = 0,
    this.activePeers = 0,
    this.floodfills = 0,
    this.participatingTunnels = 0,
    this.inboundTunnels = 0,
    this.outboundTunnels = 0,
    this.tunnelSuccessRate = 0,
  });

  final String version;
  final bool ready;
  final String netStatusText;
  final int uptimeMs;
  final double inboundBps;
  final double outboundBps;
  final int knownPeers;
  final int activePeers;
  final int floodfills;
  final int participatingTunnels;
  final int inboundTunnels;
  final int outboundTunnels;
  final int tunnelSuccessRate;

  factory RouterStats.fromJson(Map<String, dynamic>? json) {
    json ??= {};
    return RouterStats(
      version: '${json['version'] ?? ''}',
      ready: json['ready'] == true,
      netStatusText: '${json['netStatusText'] ?? 'Unknown'}',
      uptimeMs: _asInt(json['uptimeMs']),
      inboundBps: _asDouble(json['inboundBps']),
      outboundBps: _asDouble(json['outboundBps']),
      knownPeers: _asInt(json['knownPeers']),
      activePeers: _asInt(json['activePeers']),
      floodfills: _asInt(json['floodfills']),
      participatingTunnels: _asInt(json['participatingTunnels']),
      inboundTunnels: _asInt(json['inboundTunnels']),
      outboundTunnels: _asInt(json['outboundTunnels']),
      tunnelSuccessRate: _asInt(json['tunnelSuccessRate']),
    );
  }
}

class ProcessStatus {
  ProcessStatus({
    this.state = 'stopped',
    this.pid = 0,
    this.version = '',
    this.lastError = '',
  });
  final String state;
  final int pid;
  final String version;
  final String lastError;

  factory ProcessStatus.fromJson(Map<String, dynamic>? json) {
    json ??= {};
    return ProcessStatus(
      state: '${json['state'] ?? 'stopped'}',
      pid: _asInt(json['pid']),
      version: '${json['version'] ?? ''}',
      lastError: '${json['lastError'] ?? ''}',
    );
  }
}

class BandwidthSample {
  BandwidthSample({
    required this.t,
    required this.inboundBps,
    required this.outboundBps,
  });
  final int t;
  final double inboundBps;
  final double outboundBps;

  factory BandwidthSample.fromJson(Map<String, dynamic> json) =>
      BandwidthSample(
        t: _asInt(json['t']),
        inboundBps: _asDouble(json['inboundBps']),
        outboundBps: _asDouble(json['outboundBps']),
      );
}

class ServiceConfig {
  ServiceConfig({
    this.enabled = false,
    this.address = '127.0.0.1',
    this.port = 0,
  });
  bool enabled;
  String address;
  int port;

  factory ServiceConfig.fromJson(Map<String, dynamic>? json) {
    json ??= {};
    return ServiceConfig(
      enabled: json['enabled'] == true,
      address: '${json['address'] ?? '127.0.0.1'}',
      port: _asInt(json['port']),
    );
  }

  Map<String, dynamic> toJson() => {
    'enabled': enabled,
    'address': address,
    'port': port,
  };
}

class AppRouterConfig {
  AppRouterConfig();

  String ifname = '';
  String ifname4 = '';
  String ifname6 = '';
  String address4 = '';
  String address6 = '';
  String port = '';
  String host = '';
  bool ipv4 = true;
  bool ipv6 = false;
  bool nat = true;
  bool notransit = false;
  bool floodfill = false;
  String bandwidth = 'L';
  int share = 100;
  bool upnp = true;
  String loglevel = 'info';
  ServiceConfig httpproxy = ServiceConfig(enabled: true, port: 4444);
  ServiceConfig socksproxy = ServiceConfig(enabled: true, port: 4447);
  ServiceConfig sam = ServiceConfig(enabled: true, port: 7656);
  ServiceConfig i2cp = ServiceConfig(port: 7654);
  ServiceConfig bob = ServiceConfig(port: 2827);
  ServiceConfig i2pcontrol = ServiceConfig(enabled: true, port: 7650);
  ServiceConfig webconsole = ServiceConfig(enabled: true, port: 7070);
  String httpOutproxy = '';
  String socksOutproxy = '';
  bool socksOutproxyEnabled = false;
  String reseedUrls = '';
  bool reseedVerify = true;
  bool addressbookEnabled = true;
  String addressbookDefaultUrl = '';
  String addressbookSubscriptions = '';

  void copyFrom(AppRouterConfig other) {
    final next = AppRouterConfig.fromJson(other.toJson());
    ifname = next.ifname;
    ifname4 = next.ifname4;
    ifname6 = next.ifname6;
    address4 = next.address4;
    address6 = next.address6;
    port = next.port;
    host = next.host;
    ipv4 = next.ipv4;
    ipv6 = next.ipv6;
    nat = next.nat;
    notransit = next.notransit;
    floodfill = next.floodfill;
    bandwidth = next.bandwidth;
    share = next.share;
    upnp = next.upnp;
    loglevel = next.loglevel;
    httpproxy = next.httpproxy;
    socksproxy = next.socksproxy;
    sam = next.sam;
    i2cp = next.i2cp;
    bob = next.bob;
    i2pcontrol = next.i2pcontrol;
    webconsole = next.webconsole;
    httpOutproxy = next.httpOutproxy;
    socksOutproxy = next.socksOutproxy;
    socksOutproxyEnabled = next.socksOutproxyEnabled;
    reseedUrls = next.reseedUrls;
    reseedVerify = next.reseedVerify;
    addressbookEnabled = next.addressbookEnabled;
    addressbookDefaultUrl = next.addressbookDefaultUrl;
    addressbookSubscriptions = next.addressbookSubscriptions;
  }

  factory AppRouterConfig.fromJson(Map<String, dynamic>? json) {
    final c = AppRouterConfig();
    if (json == null) return c;
    c.ifname = '${json['ifname'] ?? ''}';
    c.ifname4 = '${json['ifname4'] ?? ''}';
    c.ifname6 = '${json['ifname6'] ?? ''}';
    c.address4 = '${json['address4'] ?? ''}';
    c.address6 = '${json['address6'] ?? ''}';
    c.port = '${json['port'] ?? ''}';
    c.host = '${json['host'] ?? ''}';
    c.ipv4 = json['ipv4'] != false;
    c.ipv6 = json['ipv6'] == true;
    c.nat = json['nat'] != false;
    c.notransit = json['notransit'] == true;
    c.floodfill = json['floodfill'] == true;
    c.bandwidth = '${json['bandwidth'] ?? 'L'}';
    c.share = _asInt(json['share'] ?? 100);
    c.upnp = json['upnp'] != false;
    c.loglevel = '${json['loglevel'] ?? 'info'}';
    c.httpproxy = ServiceConfig.fromJson(
      json['httpproxy'] as Map<String, dynamic>?,
    );
    c.socksproxy = ServiceConfig.fromJson(
      json['socksproxy'] as Map<String, dynamic>?,
    );
    c.sam = ServiceConfig.fromJson(json['sam'] as Map<String, dynamic>?);
    c.i2cp = ServiceConfig.fromJson(json['i2cp'] as Map<String, dynamic>?);
    c.bob = ServiceConfig.fromJson(json['bob'] as Map<String, dynamic>?);
    c.i2pcontrol = ServiceConfig.fromJson(
      json['i2pcontrol'] as Map<String, dynamic>?,
    );
    c.webconsole = ServiceConfig.fromJson(
      json['webconsole'] as Map<String, dynamic>?,
    );
    c.httpOutproxy = '${json['httpOutproxy'] ?? ''}';
    c.socksOutproxy = '${json['socksOutproxy'] ?? ''}';
    c.socksOutproxyEnabled = json['socksOutproxyEnabled'] == true;
    c.reseedUrls = '${json['reseedUrls'] ?? ''}';
    c.reseedVerify = json['reseedVerify'] != false;
    c.addressbookEnabled = json['addressbookEnabled'] != false;
    c.addressbookDefaultUrl = '${json['addressbookDefaultUrl'] ?? ''}';
    c.addressbookSubscriptions = '${json['addressbookSubscriptions'] ?? ''}';
    return c;
  }

  Map<String, dynamic> toJson() => {
    'ifname': ifname,
    'ifname4': ifname4,
    'ifname6': ifname6,
    'address4': address4,
    'address6': address6,
    'port': port,
    'host': host,
    'ipv4': ipv4,
    'ipv6': ipv6,
    'nat': nat,
    'notransit': notransit,
    'floodfill': floodfill,
    'bandwidth': bandwidth,
    'share': share,
    'upnp': upnp,
    'loglevel': loglevel,
    'httpproxy': httpproxy.toJson(),
    'socksproxy': socksproxy.toJson(),
    'sam': sam.toJson(),
    'i2cp': i2cp.toJson(),
    'bob': bob.toJson(),
    'i2pcontrol': i2pcontrol.toJson(),
    'webconsole': webconsole.toJson(),
    'httpOutproxy': httpOutproxy,
    'socksOutproxy': socksOutproxy,
    'socksOutproxyEnabled': socksOutproxyEnabled,
    'reseedUrls': reseedUrls,
    'reseedVerify': reseedVerify,
    'addressbookEnabled': addressbookEnabled,
    'addressbookDefaultUrl': addressbookDefaultUrl,
    'addressbookSubscriptions': addressbookSubscriptions,
  };
}

class StatusSnapshot {
  StatusSnapshot({
    ProcessStatus? process,
    RouterStats? router,
    AppRouterConfig? config,
    this.controlOk = false,
    this.controlErr = '',
    this.webMode = false,
    List<BandwidthSample>? history,
    Map<String, String>? proxies,
    Reachability? reachability,
    List<LiveTunnel>? liveTunnels,
  }) : process = process ?? ProcessStatus(),
       router = router ?? RouterStats(),
       config = config ?? AppRouterConfig(),
       history = history ?? const [],
       proxies = proxies ?? const {},
       reachability = reachability ?? Reachability(),
       liveTunnels = liveTunnels ?? const [];

  final ProcessStatus process;
  final RouterStats router;
  final AppRouterConfig config;
  final bool controlOk;
  final String controlErr;
  final bool webMode;
  final List<BandwidthSample> history;
  final Map<String, String> proxies;
  final Reachability reachability;
  final List<LiveTunnel> liveTunnels;

  factory StatusSnapshot.fromJson(Map<String, dynamic> json) {
    final history = (json['history'] as List? ?? [])
        .whereType<Map>()
        .map((e) => BandwidthSample.fromJson(Map<String, dynamic>.from(e)))
        .toList();
    final proxies = <String, String>{};
    (json['proxies'] as Map? ?? {}).forEach((k, v) => proxies['$k'] = '$v');
    final liveRaw = json['liveTunnels'];
    final liveList = liveRaw is Map
        ? (liveRaw['tunnels'] as List? ?? [])
        : const [];
    return StatusSnapshot(
      process: ProcessStatus.fromJson(json['process'] as Map<String, dynamic>?),
      router: RouterStats.fromJson(json['router'] as Map<String, dynamic>?),
      config: AppRouterConfig.fromJson(json['config'] as Map<String, dynamic>?),
      controlOk: json['controlOk'] == true,
      controlErr: '${json['controlErr'] ?? ''}',
      webMode: json['webMode'] == true,
      history: history,
      proxies: proxies,
      reachability: Reachability.fromJson(
        json['reachability'] as Map<String, dynamic>?,
      ),
      liveTunnels: liveList
          .whereType<Map>()
          .map((e) => LiveTunnel.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
    );
  }
}

class HostInterface {
  HostInterface({
    required this.name,
    required this.up,
    required this.loopback,
    required this.pointToPoint,
    required this.addresses,
  });
  final String name;
  final bool up;
  final bool loopback;
  final bool pointToPoint;
  final List<String> addresses;

  factory HostInterface.fromJson(Map<String, dynamic> json) {
    final addrs = (json['addresses'] as List? ?? [])
        .whereType<Map>()
        .map((e) => '${e['ip']}')
        .toList();
    return HostInterface(
      name: '${json['name']}',
      up: json['up'] == true,
      loopback: json['loopback'] == true,
      pointToPoint: json['pointToPoint'] == true,
      addresses: addrs,
    );
  }
}

class TunnelEntry {
  TunnelEntry({
    this.name = '',
    this.type = 'client',
    this.address = '127.0.0.1',
    this.host = '127.0.0.1',
    this.port = '',
    this.destination = '',
    this.destinationPort = '',
    this.keys = '',
    this.inport = '',
    this.accessList = '',
    this.inboundLength = '3',
    this.outboundLength = '3',
    this.inboundQuantity = '5',
    this.outboundQuantity = '5',
    this.signatureType = '',
    this.b32 = '',
    this.enabled = true,
  });

  String name;
  String type;
  String address;
  String host;
  String port;
  String destination;
  String destinationPort;
  String keys;
  String inport;
  String accessList;
  String inboundLength;
  String outboundLength;
  String inboundQuantity;
  String outboundQuantity;
  String signatureType;
  String b32;
  bool enabled;

  factory TunnelEntry.fromJson(Map<String, dynamic> json) => TunnelEntry(
    name: '${json['name'] ?? ''}',
    type: '${json['type'] ?? 'client'}',
    address: '${json['address'] ?? ''}',
    host: '${json['host'] ?? ''}',
    port: '${json['port'] ?? ''}',
    destination: '${json['destination'] ?? ''}',
    destinationPort:
        '${json['destinationport'] ?? json['destinationPort'] ?? ''}',
    keys: '${json['keys'] ?? ''}',
    inport: '${json['inport'] ?? ''}',
    accessList: '${json['accesslist'] ?? json['accessList'] ?? ''}',
    inboundLength: '${json['inboundLength'] ?? ''}',
    outboundLength: '${json['outboundLength'] ?? ''}',
    inboundQuantity: '${json['inboundQuantity'] ?? ''}',
    outboundQuantity: '${json['outboundQuantity'] ?? ''}',
    signatureType: '${json['signaturetype'] ?? json['signatureType'] ?? ''}',
    b32: '${json['b32'] ?? ''}',
    enabled: json['enabled'] != false,
  );

  TunnelEntry copy() => TunnelEntry.fromJson(toJson());

  Map<String, dynamic> toJson() => {
    'name': name,
    'type': type,
    'address': address,
    'host': host,
    'port': port,
    'destination': destination,
    'destinationport': destinationPort,
    'keys': keys,
    'inport': inport,
    'accesslist': accessList,
    'inboundLength': inboundLength,
    'outboundLength': outboundLength,
    'inboundQuantity': inboundQuantity,
    'outboundQuantity': outboundQuantity,
    'signaturetype': signatureType,
    'b32': b32,
    'enabled': enabled,
  };
}

class NetworkFormDraft {
  NetworkFormDraft({
    required this.cfg,
    required this.savedBaseline,
    required this.port,
    required this.host,
    required this.natGateway,
    required this.savedGateway,
    required this.address4,
    required this.address6,
    required this.bandwidth,
    required this.share,
    required this.reseed,
    required this.ifname,
    required this.ifname4,
    required this.ifname6,
  });

  final AppRouterConfig cfg;
  final AppRouterConfig savedBaseline;
  final String port;
  final String host;
  final String natGateway;
  final String savedGateway;
  final String address4;
  final String address6;
  final String bandwidth;
  final String share;
  final String reseed;
  final String ifname;
  final String ifname4;
  final String ifname6;
}

class TunnelFormDraft {
  TunnelFormDraft({
    required this.filter,
    required this.category,
    required this.selectedName,
    required this.originalName,
    required this.type,
    required this.creating,
    required this.pendingEnabled,
    required this.dirty,
    required this.name,
    required this.host,
    required this.port,
    required this.keys,
    required this.dest,
    required this.inHops,
    required this.outHops,
    required this.inQty,
    required this.outQty,
  });

  final String filter;
  final String category;
  final String? selectedName;
  final String originalName;
  final String type;
  final bool creating;
  final bool pendingEnabled;
  final bool dirty;
  final String name;
  final String host;
  final String port;
  final String keys;
  final String dest;
  final String inHops;
  final String outHops;
  final String inQty;
  final String outQty;
}

class AddressEntry {
  AddressEntry({
    required this.host,
    required this.destination,
    required this.source,
  });
  final String host;
  final String destination;
  final String source;
  factory AddressEntry.fromJson(Map<String, dynamic> json) => AddressEntry(
    host: '${json['host']}',
    destination: '${json['destination']}',
    source: '${json['source']}',
  );
}

class DestKey {
  DestKey({
    required this.name,
    this.path = '',
    this.b32 = '',
    this.destination = '',
    this.signatureType = 7,
    this.error = '',
  });
  final String name;
  final String path;
  final String b32;
  final String destination;
  final int signatureType;
  final String error;
  factory DestKey.fromJson(Map<String, dynamic> json) => DestKey(
    name: '${json['name'] ?? ''}',
    path: '${json['path'] ?? ''}',
    b32: '${json['b32'] ?? ''}',
    destination: '${json['destination'] ?? ''}',
    signatureType: _asInt(json['signatureType']),
    error: '${json['error'] ?? ''}',
  );
}

class Eepsite {
  Eepsite({
    required this.id,
    required this.name,
    this.slug = '',
    this.mode = 'static',
    this.root = '',
    this.proxyPort = 0,
    this.localPort = 0,
    this.keys = '',
    this.running = false,
    this.b32 = '',
    this.destination = '',
    this.localUrl = '',
    this.directoryListing = false,
    this.rewriteOrigin = true,
    this.custom404 = '',
    this.readOnly = false,
    this.rateLimit = 0,
    this.securityHeaders = false,
    this.vanityHost = '',
    this.inboundLength = '3',
    this.outboundLength = '3',
    this.inboundQuantity = '5',
    this.outboundQuantity = '5',
    this.requestsPerMin = 0,
    this.sparkline = const [],
    this.health = '',
    this.tunnel = '',
  });
  final String id;
  String name;
  final String slug;
  final String mode;
  final String root;
  final int proxyPort;
  final int localPort;
  final String keys;
  bool running;
  final String b32;
  final String destination;
  final String localUrl;
  bool directoryListing;
  bool rewriteOrigin;
  String custom404;
  bool readOnly;
  int rateLimit;
  bool securityHeaders;
  String vanityHost;
  String inboundLength;
  String outboundLength;
  String inboundQuantity;
  String outboundQuantity;
  double requestsPerMin;
  List<int> sparkline;
  String health;
  String tunnel;
  factory Eepsite.fromJson(Map<String, dynamic> json) => Eepsite(
    id: '${json['id'] ?? ''}',
    name: '${json['name'] ?? ''}',
    slug: '${json['slug'] ?? ''}',
    mode: '${json['mode'] ?? 'static'}',
    root: '${json['root'] ?? ''}',
    proxyPort: _asInt(json['proxyPort']),
    localPort: _asInt(json['localPort']),
    keys: '${json['keys'] ?? ''}',
    running: json['running'] == true,
    b32: '${json['b32'] ?? ''}',
    destination: '${json['destination'] ?? ''}',
    localUrl: '${json['localUrl'] ?? ''}',
    directoryListing: json['directoryListing'] == true,
    rewriteOrigin: json['rewriteOrigin'] != false,
    custom404: '${json['custom404'] ?? ''}',
    readOnly: json['readOnly'] == true,
    rateLimit: _asInt(json['rateLimit']),
    securityHeaders: json['securityHeaders'] == true,
    vanityHost: '${json['vanityHost'] ?? ''}',
    inboundLength: '${json['inboundLength'] ?? '3'}',
    outboundLength: '${json['outboundLength'] ?? '3'}',
    inboundQuantity: '${json['inboundQuantity'] ?? '5'}',
    outboundQuantity: '${json['outboundQuantity'] ?? '5'}',
    requestsPerMin: _asDouble(json['requestsPerMin']),
    sparkline: [
      for (final n in (json['sparkline'] as List? ?? const [])) _asInt(n),
    ],
    health: '${json['health'] ?? ''}',
    tunnel: '${json['tunnel'] ?? ''}',
  );
}

class DirectorySite {
  DirectorySite({
    required this.host,
    required this.name,
    required this.category,
    required this.description,
  });
  final String host;
  final String name;
  final String category;
  final String description;
  factory DirectorySite.fromJson(Map<String, dynamic> json) => DirectorySite(
    host: '${json['host'] ?? ''}',
    name: '${json['name'] ?? ''}',
    category: '${json['category'] ?? ''}',
    description: '${json['description'] ?? ''}',
  );
}

class DesktopSettings {
  DesktopSettings({
    this.minimizeToTray = true,
    this.notifications = true,
    this.startOnLogin = false,
    this.accent = 'teal',
    this.themeMode = 'system',
    this.natpmp = false,
    this.natpmpGateway = '',
    this.torrentsLayout = 'classic',
    this.browserId = '',
    this.ephemeralBrowser = false,
  });
  bool minimizeToTray;
  bool notifications;
  bool startOnLogin;
  String accent;
  String themeMode;
  bool natpmp;
  String natpmpGateway;
  String torrentsLayout;
  String browserId;
  bool ephemeralBrowser;
  factory DesktopSettings.fromJson(Map<String, dynamic>? json) {
    json ??= {};
    return DesktopSettings(
      minimizeToTray: json['minimizeToTray'] != false,
      notifications: json['notifications'] != false,
      startOnLogin: json['startOnLogin'] == true,
      accent: '${json['accent'] ?? 'teal'}',
      themeMode: '${json['themeMode'] ?? 'system'}',
      natpmp: json['natpmp'] == true,
      natpmpGateway: '${json['natpmpGateway'] ?? ''}',
      torrentsLayout: '${json['torrentsLayout'] ?? 'classic'}',
      browserId: '${json['browserId'] ?? ''}',
      ephemeralBrowser: json['ephemeralBrowser'] == true,
    );
  }
  Map<String, dynamic> toJson() => {
    'minimizeToTray': minimizeToTray,
    'notifications': notifications,
    'startOnLogin': startOnLogin,
    'accent': accent,
    'themeMode': themeMode,
    'natpmp': natpmp,
    'natpmpGateway': natpmpGateway,
    'torrentsLayout': torrentsLayout,
    'browserId': browserId,
    'ephemeralBrowser': ephemeralBrowser,
  };
}

class RouteReport {
  RouteReport({
    this.ifname = '',
    this.ipv4 = '',
    this.defaultIfname = '',
    this.isDefaultRoute = true,
    this.routedVia = '',
    this.routeLine = '',
    this.ruleLine = '',
    this.table = '',
    this.status = 'ok',
    this.warning = '',
    this.commands = const [],
  });
  final String ifname;
  final String ipv4;
  final String defaultIfname;
  final bool isDefaultRoute;
  final String routedVia;
  final String routeLine;
  final String ruleLine;
  final String table;
  final String status;
  final String warning;
  final List<String> commands;
  factory RouteReport.fromJson(Map<String, dynamic>? json) {
    json ??= {};
    return RouteReport(
      ifname: '${json['ifname'] ?? ''}',
      ipv4: '${json['ipv4'] ?? ''}',
      defaultIfname: '${json['defaultIfname'] ?? ''}',
      isDefaultRoute: json['isDefaultRoute'] != false,
      routedVia: '${json['routedVia'] ?? ''}',
      routeLine: '${json['routeLine'] ?? ''}',
      ruleLine: '${json['ruleLine'] ?? ''}',
      table: '${json['table'] ?? ''}',
      status: '${json['status'] ?? 'ok'}',
      warning: '${json['warning'] ?? ''}',
      commands: (json['commands'] as List? ?? []).map((e) => '$e').toList(),
    );
  }
}

class Reachability {
  Reachability({this.label = '', this.explanation = '', this.detail = ''});
  final String label;
  final String explanation;
  final String detail;

  factory Reachability.fromJson(Map<String, dynamic>? json) {
    json ??= {};
    return Reachability(
      label: '${json['label'] ?? ''}',
      explanation: '${json['explanation'] ?? ''}',
      detail: '${json['detail'] ?? ''}',
    );
  }
}

class LiveHop {
  LiveHop({required this.label, this.role = ''});
  final String label;
  final String role;

  factory LiveHop.fromJson(Map<String, dynamic> json) =>
      LiveHop(label: '${json['label'] ?? ''}', role: '${json['role'] ?? ''}');
}

class LiveTunnel {
  LiveTunnel({
    required this.direction,
    required this.id,
    this.state = '',
    this.bytes = '',
    this.hops = const [],
  });
  final String direction;
  final String id;
  final String state;
  final String bytes;
  final List<LiveHop> hops;

  factory LiveTunnel.fromJson(Map<String, dynamic> json) => LiveTunnel(
    direction: '${json['direction'] ?? ''}',
    id: '${json['id'] ?? ''}',
    state: '${json['state'] ?? ''}',
    bytes: '${json['bytes'] ?? ''}',
    hops: (json['hops'] as List? ?? [])
        .whereType<Map>()
        .map((e) => LiveHop.fromJson(Map<String, dynamic>.from(e)))
        .toList(),
  );
}

class BrowserInfo {
  BrowserInfo({
    required this.id,
    required this.name,
    required this.kind,
    this.source = '',
    this.path = '',
    this.flatpak = '',
  });
  final String id;
  final String name;
  final String kind;
  final String source;
  final String path;
  final String flatpak;
  factory BrowserInfo.fromJson(Map<String, dynamic> json) => BrowserInfo(
    id: '${json['id']}',
    name: '${json['name']}',
    kind: '${json['kind']}',
    source: '${json['source'] ?? ''}',
    path: '${json['path'] ?? ''}',
    flatpak: '${json['flatpak'] ?? ''}',
  );

  String get sourceLabel {
    switch (source) {
      case 'flatpak':
        return 'Flatpak';
      case 'desktop':
        return 'Discovered';
      case 'custom':
        return 'Custom';
      case 'native':
        return 'Native';
      default:
        return source.isEmpty ? 'Native' : source;
    }
  }

  String get kindLabel {
    switch (kind) {
      case 'firefox':
        return 'Firefox';
      case 'chromium':
        return 'Chromium';
      case 'generic':
        return 'Generic';
      default:
        return kind;
    }
  }

  bool get isolatesProxy {
    if (kind == 'firefox' || kind == 'chromium') return true;
    final lowerId = id.toLowerCase();
    if (lowerId == 'qutebrowser' || lowerId.contains('qutebrowser')) {
      return true;
    }
    final base = path.split(RegExp(r'[/\\]')).last.toLowerCase();
    if (base == 'qutebrowser') return true;
    if (flatpak.toLowerCase() == 'org.qutebrowser.qutebrowser') return true;
    return name.toLowerCase().contains('qutebrowser');
  }
}

class CustomBrowser {
  CustomBrowser({
    this.id = '',
    required this.name,
    required this.kind,
    this.path = '',
    this.flatpak = '',
    this.extraArgs = const [],
  });
  final String id;
  final String name;
  final String kind;
  final String path;
  final String flatpak;
  final List<String> extraArgs;

  String get target => path.isNotEmpty ? path : flatpak;

  factory CustomBrowser.fromJson(Map<String, dynamic> json) => CustomBrowser(
    id: '${json['id'] ?? ''}',
    name: '${json['name'] ?? ''}',
    kind: '${json['kind'] ?? 'generic'}',
    path: '${json['path'] ?? ''}',
    flatpak: '${json['flatpak'] ?? ''}',
    extraArgs: (json['extraArgs'] as List? ?? [])
        .map((e) => '$e')
        .where((e) => e.isNotEmpty)
        .toList(),
  );

  Map<String, dynamic> toJson() => {
    if (id.isNotEmpty) 'id': id,
    'name': name,
    'kind': kind,
    if (path.isNotEmpty) 'path': path,
    if (flatpak.isNotEmpty) 'flatpak': flatpak,
    if (extraArgs.isNotEmpty) 'extraArgs': extraArgs,
  };
}

class LogLine {
  LogLine({required this.raw, required this.level});
  final String raw;
  final String level;
  factory LogLine.fromJson(Map<String, dynamic> json) =>
      LogLine(raw: '${json['raw'] ?? ''}', level: '${json['level'] ?? 'info'}');
}

String formatChecked(DateTime time) {
  final suffix = time.hour >= 12 ? 'PM' : 'AM';
  var hour = time.hour % 12;
  if (hour == 0) hour = 12;
  final minute = time.minute.toString().padLeft(2, '0');
  final second = time.second.toString().padLeft(2, '0');
  return 'Checked $hour:$minute:$second $suffix';
}

int _asInt(dynamic v) {
  if (v is int) return v;
  if (v is double) return v.toInt();
  return int.tryParse('$v') ?? 0;
}

double _asDouble(dynamic v) {
  if (v is double) return v;
  if (v is int) return v.toDouble();
  return double.tryParse('$v') ?? 0;
}

String formatUptime(int ms) {
  final d = Duration(milliseconds: ms);
  final h = d.inHours;
  final m = d.inMinutes.remainder(60);
  final s = d.inSeconds.remainder(60);
  if (h > 0) return '${h}h ${m}m';
  if (m > 0) return '${m}m ${s}s';
  return '${s}s';
}

String formatUptimeLong(int ms) {
  final d = Duration(milliseconds: ms);
  if (d.inDays > 0) {
    return '${d.inDays}d ${d.inHours.remainder(24)}h';
  }
  return formatUptime(ms);
}

String formatRate(double bps) {
  final kb = bps / 1024.0;
  if (kb >= 1024) return '${(kb / 1024).toStringAsFixed(2)} MB/s';
  return '${kb.toStringAsFixed(1)} KB/s';
}

String formatBytes(int bytes) {
  final value = bytes < 0 ? 0 : bytes;
  if (value >= 1024 * 1024 * 1024) {
    return '${(value / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB';
  }
  if (value >= 1024 * 1024) {
    return '${(value / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
  if (value >= 1024) {
    return '${(value / 1024).toStringAsFixed(1)} KB';
  }
  return '$value B';
}

String formatCount(int value) {
  final digits = value.toString();
  final buf = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    final fromEnd = digits.length - i;
    buf.write(digits[i]);
    if (fromEnd > 1 && fromEnd % 3 == 1) buf.write(',');
  }
  return buf.toString();
}

class CountryMetric {
  CountryMetric({
    required this.code,
    required this.name,
    required this.count,
    this.lat = 0,
    this.lon = 0,
    this.mapped = false,
  });

  final String code;
  final String name;
  final int count;
  final double lat;
  final double lon;
  final bool mapped;

  factory CountryMetric.fromJson(Map<String, dynamic> json) => CountryMetric(
    code: '${json['code'] ?? ''}',
    name: '${json['name'] ?? ''}',
    count: _asInt(json['count']),
    lat: _asDouble(json['lat']),
    lon: _asDouble(json['lon']),
    mapped: json['mapped'] == true,
  );
}

class TrendPoint {
  TrendPoint({required this.t, required this.value});
  final int t;
  final int value;

  factory TrendPoint.fromJson(Map<String, dynamic> json) =>
      TrendPoint(t: _asInt(json['t']), value: _asInt(json['value']));
}

class MetricsSnapshot {
  MetricsSnapshot({
    this.downloadedBytes = 0,
    this.downloadedAvailable = false,
    this.uploadedBytes = 0,
    this.uploadedAvailable = false,
    this.bandwidthBytes = 0,
    this.bandwidthAvailable = false,
    this.lifetimePeers = 0,
    this.lifetimePeersAvailable = false,
    this.countriesAvailable = false,
    this.countriesReason = 'Metrics are unavailable.',
    this.countryTotal = 0,
    this.countries = const [],
    this.activePeers = 0,
    this.activePeersAvailable = false,
    this.activeCountriesAvailable = false,
    this.activeCountriesReason = '',
    this.activeCountryTotal = 0,
    this.activeCountries = const [],
    this.attribution = '',
    this.downloadBps = 0,
    this.uploadBps = 0,
    this.bandwidthHistoryAvailable = false,
    this.bandwidthHistoryReason = '',
    this.bandwidthHistory1h = const [],
    this.bandwidthHistory24h = const [],
    this.bandwidthHistory7d = const [],
    this.bandwidthHistorySpanSeconds = 0,
    this.trafficSplitAvailable = false,
    this.trafficSplitReason = '',
    this.trafficWindowSeconds = 0,
    this.trafficWindowLabel = '',
    this.ownBytes = 0,
    this.transitBytes = 0,
    this.ownPercent = 0,
    this.transitPercent = 0,
    this.tunnelHealthAvailable = false,
    this.tunnelHealthReason = '',
    this.tunnelSuccessRate = 0,
    this.tunnelHealthLabel = '',
    this.tunnelSuccessTrend = const [],
    this.inboundTunnels = 0,
    this.outboundTunnels = 0,
    this.transitTunnels = 0,
    this.transportMixAvailable = false,
    this.transportMixReason = '',
    this.connectedPeers = 0,
    this.ntcp2Peers = 0,
    this.ssu2Peers = 0,
    this.ipv4Peers = 0,
    this.ipv6Peers = 0,
    this.uptimeAvailable = false,
    this.uptimeMs = 0,
    this.longestUptimeMs = 0,
    this.longestUptimeAvailable = false,
    this.knownRouters = 0,
    this.knownRoutersAvailable = false,
    this.floodfills = 0,
    this.floodfillsAvailable = false,
    this.reachableOk = false,
    this.reachableLabel = '',
    this.reachableOkPercent = 0,
    this.reachableHistoryAvailable = false,
    this.reachableHistoryReason = '',
    this.reachableHistorySeconds = 0,
    this.reachableHistoryLabel = '',
    PeerQualitySummary? peerQuality,
  }) : peerQuality = peerQuality ?? PeerQualitySummary();

  final int downloadedBytes;
  final bool downloadedAvailable;
  final int uploadedBytes;
  final bool uploadedAvailable;
  final int bandwidthBytes;
  final bool bandwidthAvailable;
  final int lifetimePeers;
  final bool lifetimePeersAvailable;
  final bool countriesAvailable;
  final String countriesReason;
  final int countryTotal;
  final List<CountryMetric> countries;
  final int activePeers;
  final bool activePeersAvailable;
  final bool activeCountriesAvailable;
  final String activeCountriesReason;
  final int activeCountryTotal;
  final List<CountryMetric> activeCountries;
  final String attribution;
  final double downloadBps;
  final double uploadBps;
  final bool bandwidthHistoryAvailable;
  final String bandwidthHistoryReason;
  final List<BandwidthSample> bandwidthHistory1h;
  final List<BandwidthSample> bandwidthHistory24h;
  final List<BandwidthSample> bandwidthHistory7d;
  final int bandwidthHistorySpanSeconds;
  final bool trafficSplitAvailable;
  final String trafficSplitReason;
  final int trafficWindowSeconds;
  final String trafficWindowLabel;
  final int ownBytes;
  final int transitBytes;
  final int ownPercent;
  final int transitPercent;
  final bool tunnelHealthAvailable;
  final String tunnelHealthReason;
  final int tunnelSuccessRate;
  final String tunnelHealthLabel;
  final List<TrendPoint> tunnelSuccessTrend;
  final int inboundTunnels;
  final int outboundTunnels;
  final int transitTunnels;
  final bool transportMixAvailable;
  final String transportMixReason;
  final int connectedPeers;
  final int ntcp2Peers;
  final int ssu2Peers;
  final int ipv4Peers;
  final int ipv6Peers;
  final bool uptimeAvailable;
  final int uptimeMs;
  final int longestUptimeMs;
  final bool longestUptimeAvailable;
  final int knownRouters;
  final bool knownRoutersAvailable;
  final int floodfills;
  final bool floodfillsAvailable;
  final bool reachableOk;
  final String reachableLabel;
  final double reachableOkPercent;
  final bool reachableHistoryAvailable;
  final String reachableHistoryReason;
  final int reachableHistorySeconds;
  final String reachableHistoryLabel;
  final PeerQualitySummary peerQuality;

  factory MetricsSnapshot.unavailable([
    String reason = 'Metrics are unavailable.',
  ]) => MetricsSnapshot(
    countriesReason: reason,
    activeCountriesReason: reason,
    bandwidthHistoryReason: reason,
    trafficSplitReason: reason,
    tunnelHealthReason: reason,
    transportMixReason: reason,
    reachableHistoryReason: reason,
    peerQuality: PeerQualitySummary(reason: reason),
  );

  factory MetricsSnapshot.fromJson(Map<String, dynamic> json) =>
      MetricsSnapshot(
        downloadedBytes: _asInt(json['downloadedBytes']),
        downloadedAvailable: json['downloadedAvailable'] == true,
        uploadedBytes: _asInt(json['uploadedBytes']),
        uploadedAvailable: json['uploadedAvailable'] == true,
        bandwidthBytes: _asInt(json['bandwidthBytes']),
        bandwidthAvailable: json['bandwidthAvailable'] == true,
        lifetimePeers: _asInt(json['lifetimePeers']),
        lifetimePeersAvailable: json['lifetimePeersAvailable'] == true,
        countriesAvailable: json['countriesAvailable'] == true,
        countriesReason: '${json['countriesReason'] ?? ''}',
        countryTotal: _asInt(json['countryTotal']),
        countries: _countries(json['countries']),
        activePeers: _asInt(json['activePeers']),
        activePeersAvailable: json['activePeersAvailable'] == true,
        activeCountriesAvailable: json['activeCountriesAvailable'] == true,
        activeCountriesReason: '${json['activeCountriesReason'] ?? ''}',
        activeCountryTotal: _asInt(json['activeCountryTotal']),
        activeCountries: _countries(json['activeCountries']),
        attribution: '${json['attribution'] ?? ''}',
        downloadBps: _asDouble(json['downloadBps']),
        uploadBps: _asDouble(json['uploadBps']),
        bandwidthHistoryAvailable: json['bandwidthHistoryAvailable'] == true,
        bandwidthHistoryReason: '${json['bandwidthHistoryReason'] ?? ''}',
        bandwidthHistory1h: _samples(json['bandwidthHistory1h']),
        bandwidthHistory24h: _samples(json['bandwidthHistory24h']),
        bandwidthHistory7d: _samples(json['bandwidthHistory7d']),
        bandwidthHistorySpanSeconds: _asInt(
          json['bandwidthHistorySpanSeconds'],
        ),
        trafficSplitAvailable: json['trafficSplitAvailable'] == true,
        trafficSplitReason: '${json['trafficSplitReason'] ?? ''}',
        trafficWindowSeconds: _asInt(json['trafficWindowSeconds']),
        trafficWindowLabel: '${json['trafficWindowLabel'] ?? ''}',
        ownBytes: _asInt(json['ownBytes']),
        transitBytes: _asInt(json['transitBytes']),
        ownPercent: _asInt(json['ownPercent']),
        transitPercent: _asInt(json['transitPercent']),
        tunnelHealthAvailable: json['tunnelHealthAvailable'] == true,
        tunnelHealthReason: '${json['tunnelHealthReason'] ?? ''}',
        tunnelSuccessRate: _asInt(json['tunnelSuccessRate']),
        tunnelHealthLabel: '${json['tunnelHealthLabel'] ?? ''}',
        tunnelSuccessTrend: (json['tunnelSuccessTrend'] as List? ?? [])
            .whereType<Map>()
            .map((e) => TrendPoint.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
        inboundTunnels: _asInt(json['inboundTunnels']),
        outboundTunnels: _asInt(json['outboundTunnels']),
        transitTunnels: _asInt(json['transitTunnels']),
        transportMixAvailable: json['transportMixAvailable'] == true,
        transportMixReason: '${json['transportMixReason'] ?? ''}',
        connectedPeers: _asInt(json['connectedPeers']),
        ntcp2Peers: _asInt(json['ntcp2Peers']),
        ssu2Peers: _asInt(json['ssu2Peers']),
        ipv4Peers: _asInt(json['ipv4Peers']),
        ipv6Peers: _asInt(json['ipv6Peers']),
        uptimeAvailable: json['uptimeAvailable'] == true,
        uptimeMs: _asInt(json['uptimeMs']),
        longestUptimeMs: _asInt(json['longestUptimeMs']),
        longestUptimeAvailable: json['longestUptimeAvailable'] == true,
        knownRouters: _asInt(json['knownRouters']),
        knownRoutersAvailable: json['knownRoutersAvailable'] == true,
        floodfills: _asInt(json['floodfills']),
        floodfillsAvailable: json['floodfillsAvailable'] == true,
        reachableOk: json['reachableOk'] == true,
        reachableLabel: '${json['reachableLabel'] ?? ''}',
        reachableOkPercent: _asDouble(json['reachableOkPercent']),
        reachableHistoryAvailable: json['reachableHistoryAvailable'] == true,
        reachableHistoryReason: '${json['reachableHistoryReason'] ?? ''}',
        reachableHistorySeconds: _asInt(json['reachableHistorySeconds']),
        reachableHistoryLabel: '${json['reachableHistoryLabel'] ?? ''}',
        peerQuality: PeerQualitySummary.fromJson(
          json['peerQuality'] as Map<String, dynamic>?,
        ),
      );
}

class PeerQualitySummary {
  PeerQualitySummary({
    this.available = false,
    this.reason = '',
    this.score = 0,
    this.rating = '',
    this.profiledPeers = 0,
    this.activeSessions = 0,
    this.goodCount = 0,
    this.fairCount = 0,
    this.poorCount = 0,
    this.unreachableCount = 0,
    this.goodPercent = 0,
    this.fairPercent = 0,
    this.poorPercent = 0,
    this.unreachablePercent = 0,
    this.tunnelAgreed = 0,
    this.tunnelDeclined = 0,
    this.tunnelNonReplied = 0,
    this.tunnelAcceptanceRate = 0,
    this.staleProfiles = 0,
    this.returnedPeers = 0,
    this.truncated = false,
  });

  final bool available;
  final String reason;
  final int score;
  final String rating;
  final int profiledPeers;
  final int activeSessions;
  final int goodCount;
  final int fairCount;
  final int poorCount;
  final int unreachableCount;
  final int goodPercent;
  final int fairPercent;
  final int poorPercent;
  final int unreachablePercent;
  final int tunnelAgreed;
  final int tunnelDeclined;
  final double tunnelNonReplied;
  final double tunnelAcceptanceRate;
  final int staleProfiles;
  final int returnedPeers;
  final bool truncated;

  factory PeerQualitySummary.fromJson(Map<String, dynamic>? json) {
    json ??= {};
    return PeerQualitySummary(
      available: json['available'] == true,
      reason: '${json['reason'] ?? ''}',
      score: _asInt(json['score']),
      rating: '${json['rating'] ?? ''}',
      profiledPeers: _asInt(json['profiledPeers']),
      activeSessions: _asInt(json['activeSessions']),
      goodCount: _asInt(json['goodCount']),
      fairCount: _asInt(json['fairCount']),
      poorCount: _asInt(json['poorCount']),
      unreachableCount: _asInt(json['unreachableCount']),
      goodPercent: _asInt(json['goodPercent']),
      fairPercent: _asInt(json['fairPercent']),
      poorPercent: _asInt(json['poorPercent']),
      unreachablePercent: _asInt(json['unreachablePercent']),
      tunnelAgreed: _asInt(json['tunnelAgreed']),
      tunnelDeclined: _asInt(json['tunnelDeclined']),
      tunnelNonReplied: _asDouble(json['tunnelNonReplied']),
      tunnelAcceptanceRate: _asDouble(json['tunnelAcceptanceRate']),
      staleProfiles: _asInt(json['staleProfiles']),
      returnedPeers: _asInt(json['returnedPeers']),
      truncated: json['truncated'] == true,
    );
  }
}

class PeerQualityPeer {
  PeerQualityPeer({
    required this.identHash,
    this.identShort = '',
    this.country = '',
    this.countryName = '',
    this.transport = '',
    this.score = 0,
    this.tier = 'poor',
    this.agreed = 0,
    this.declined = 0,
    this.nonReplied = 0,
    this.tunnelAcceptanceRate = 0,
    this.taken = 0,
    this.rejected = 0,
    this.connected = false,
    this.active = false,
    this.rxBytes = 0,
    this.txBytes = 0,
    this.lastUnreachable = 0,
    this.lastUpdate = 0,
    this.stale = false,
  });

  final String identHash;
  final String identShort;
  final String country;
  final String countryName;
  final String transport;
  final int score;
  final String tier;
  final int agreed;
  final int declined;
  final double nonReplied;
  final double tunnelAcceptanceRate;
  final int taken;
  final int rejected;
  final bool connected;
  final bool active;
  final int rxBytes;
  final int txBytes;
  final int lastUnreachable;
  final int lastUpdate;
  final bool stale;

  factory PeerQualityPeer.fromJson(Map<String, dynamic> json) =>
      PeerQualityPeer(
        identHash: '${json['identHash'] ?? ''}',
        identShort: '${json['identShort'] ?? ''}',
        country: '${json['country'] ?? ''}',
        countryName: '${json['countryName'] ?? ''}',
        transport: '${json['transport'] ?? ''}',
        score: _asInt(json['score']),
        tier: '${json['tier'] ?? 'poor'}',
        agreed: _asInt(json['agreed']),
        declined: _asInt(json['declined']),
        nonReplied: _asDouble(json['nonReplied']),
        tunnelAcceptanceRate: _asDouble(json['tunnelAcceptanceRate']),
        taken: _asInt(json['taken']),
        rejected: _asInt(json['rejected']),
        connected: json['connected'] == true,
        active: json['active'] == true,
        rxBytes: _asInt(json['rxBytes']),
        txBytes: _asInt(json['txBytes']),
        lastUnreachable: _asInt(json['lastUnreachable']),
        lastUpdate: _asInt(json['lastUpdate']),
        stale: json['stale'] == true,
      );
}

class PeerQualitySnapshot {
  PeerQualitySnapshot({PeerQualitySummary? summary, this.peers = const []})
    : summary = summary ?? PeerQualitySummary();

  final PeerQualitySummary summary;
  final List<PeerQualityPeer> peers;

  factory PeerQualitySnapshot.fromJson(Map<String, dynamic> json) =>
      PeerQualitySnapshot(
        summary: PeerQualitySummary.fromJson(json),
        peers: (json['peers'] as List? ?? [])
            .whereType<Map>()
            .map((e) => PeerQualityPeer.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
      );

  factory PeerQualitySnapshot.empty([String reason = '']) =>
      PeerQualitySnapshot(
        summary: PeerQualitySummary(available: false, reason: reason),
      );
}

class UpdateStatus {
  UpdateStatus({
    this.currentVersion = '',
    this.latestVersion = '',
    this.updateAvailable = false,
    this.releaseName = '',
    this.releaseUrl = '',
    this.releaseNotes = '',
    this.publishedAt = '',
    this.assetName = '',
    this.assetUrl = '',
    this.assetSize = 0,
    this.assetSha256 = '',
    this.appImagePath = '',
    this.canSelfUpdate = false,
    this.state = 'idle',
    this.downloadedBytes = 0,
    this.totalBytes = 0,
    this.error = '',
  });

  final String currentVersion;
  final String latestVersion;
  final bool updateAvailable;
  final String releaseName;
  final String releaseUrl;
  final String releaseNotes;
  final String publishedAt;
  final String assetName;
  final String assetUrl;
  final int assetSize;
  final String assetSha256;
  final String appImagePath;
  final bool canSelfUpdate;
  final String state;
  final int downloadedBytes;
  final int totalBytes;
  final String error;

  bool get busy =>
      state == 'checking' || state == 'downloading' || state == 'verifying';

  double? get progress {
    if (totalBytes <= 0) return null;
    return (downloadedBytes / totalBytes).clamp(0, 1);
  }

  String get pillLabel {
    switch (state) {
      case 'checking':
        return 'Checking…';
      case 'available':
        return 'Update available';
      case 'up_to_date':
        return 'Up to date';
      case 'downloading':
        return 'Downloading…';
      case 'verifying':
        return 'Verifying…';
      case 'ready_to_restart':
        return 'Ready to restart';
      case 'error':
        return 'Check failed';
      default:
        return 'Not checked';
    }
  }

  factory UpdateStatus.fromJson(Map<String, dynamic>? json) {
    json ??= {};
    return UpdateStatus(
      currentVersion: '${json['currentVersion'] ?? ''}',
      latestVersion: '${json['latestVersion'] ?? ''}',
      updateAvailable: json['updateAvailable'] == true,
      releaseName: '${json['releaseName'] ?? ''}',
      releaseUrl: '${json['releaseUrl'] ?? ''}',
      releaseNotes: '${json['releaseNotes'] ?? ''}',
      publishedAt: '${json['publishedAt'] ?? ''}',
      assetName: '${json['assetName'] ?? ''}',
      assetUrl: '${json['assetUrl'] ?? ''}',
      assetSize: _asInt(json['assetSize']),
      assetSha256: '${json['assetSha256'] ?? ''}',
      appImagePath: '${json['appImagePath'] ?? ''}',
      canSelfUpdate: json['canSelfUpdate'] == true,
      state: '${json['state'] ?? 'idle'}',
      downloadedBytes: _asInt(json['downloadedBytes']),
      totalBytes: _asInt(json['totalBytes']),
      error: '${json['error'] ?? ''}',
    );
  }

  factory UpdateStatus.demoUpToDate() => UpdateStatus(
    currentVersion: 'v0.2.1',
    latestVersion: 'v0.2.1',
    releaseName: 'v0.2.1',
    releaseUrl: 'https://github.com/didnt1able/why2p/releases/tag/v0.2.1',
    state: 'up_to_date',
  );
}

List<CountryMetric> _countries(dynamic raw) => (raw as List? ?? [])
    .whereType<Map>()
    .map((e) => CountryMetric.fromJson(Map<String, dynamic>.from(e)))
    .toList();

List<BandwidthSample> _samples(dynamic raw) => (raw as List? ?? [])
    .whereType<Map>()
    .map((e) => BandwidthSample.fromJson(Map<String, dynamic>.from(e)))
    .toList();
