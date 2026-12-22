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
  final bool directoryListing;
  bool rewriteOrigin;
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
  });
  bool minimizeToTray;
  bool notifications;
  bool startOnLogin;
  String accent;
  String themeMode;
  bool natpmp;
  String natpmpGateway;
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
  BrowserInfo({required this.id, required this.name, required this.kind});
  final String id;
  final String name;
  final String kind;
  factory BrowserInfo.fromJson(Map<String, dynamic> json) => BrowserInfo(
    id: '${json['id']}',
    name: '${json['name']}',
    kind: '${json['kind']}',
  );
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
    this.attribution = '',
  });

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
  final String attribution;

  factory MetricsSnapshot.unavailable([
    String reason = 'Metrics are unavailable.',
  ]) => MetricsSnapshot(countriesReason: reason);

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
        countries: (json['countries'] as List? ?? [])
            .whereType<Map>()
            .map((e) => CountryMetric.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
        attribution: '${json['attribution'] ?? ''}',
      );
}
