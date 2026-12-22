import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'app_controller.dart';
import 'directory_page.dart';
import 'eepsites_page.dart';
import 'main.dart';
import 'metrics_page.dart';
import 'models.dart';
import 'settings_page.dart';
import 'torrents_page.dart';
import 'widgets.dart';

class AppShell extends StatefulWidget {
  const AppShell({super.key, required this.controller});
  final AppController controller;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  int index = 0;
  bool _trayBusy = false;

  static const destinations = [
    (Icons.dashboard_outlined, Icons.dashboard, 'Dashboard'),
    (Icons.lan_outlined, Icons.lan, 'Network'),
    (Icons.alt_route_outlined, Icons.alt_route, 'Tunnels'),
    (Icons.download_outlined, Icons.download, 'Torrents'),
    (Icons.bar_chart_outlined, Icons.bar_chart, 'Metrics'),
    (Icons.menu_book_outlined, Icons.menu_book, 'Addressbook'),
    (Icons.explore_outlined, Icons.explore, 'Directory'),
    (Icons.language_outlined, Icons.language, 'Eepsites'),
    (Icons.hub_outlined, Icons.hub, 'Services'),
    (Icons.travel_explore_outlined, Icons.travel_explore, 'Browser'),
    (Icons.dns_outlined, Icons.dns, 'Router'),
    (Icons.article_outlined, Icons.article, 'Logs'),
    (Icons.settings_outlined, Icons.settings, 'Settings'),
  ];

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    if (c.connecting) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncTray());
    final extended = MediaQuery.sizeOf(context).width > 1180;
    return Scaffold(
      body: Row(
        children: [
          SizedBox(
            width: extended ? 228 : 88,
            child: SingleChildScrollView(
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: MediaQuery.sizeOf(context).height,
                ),
                child: IntrinsicHeight(
                  child: NavigationRail(
                    selectedIndex: index,
                    extended: extended,
                    onDestinationSelected: (i) {
                      setState(() => index = i);
                      if (i == 1) {
                        widget.controller.refreshDiagnostics(
                          widget.controller.status.config.ifname,
                        );
                      }
                    },
                    leading: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      child: Column(
                        children: [
                          const Icon(Icons.security, size: 28),
                          const SizedBox(height: 6),
                          Text(
                            'I2P',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                        ],
                      ),
                    ),
                    trailing: Padding(
                      padding: const EdgeInsets.only(top: 18, bottom: 16),
                      child: Column(
                        children: [
                          IconButton(
                            tooltip: 'Theme',
                            onPressed: () {
                              final next = switch (c.themeMode) {
                                ThemeMode.system => ThemeMode.light,
                                ThemeMode.light => ThemeMode.dark,
                                ThemeMode.dark => ThemeMode.system,
                              };
                              c.setTheme(next);
                            },
                            icon: Icon(switch (c.themeMode) {
                              ThemeMode.light => Icons.light_mode,
                              ThemeMode.dark => Icons.dark_mode,
                              ThemeMode.system => Icons.brightness_auto,
                            }),
                          ),
                        ],
                      ),
                    ),
                    destinations: [
                      for (final d in destinations)
                        NavigationRailDestination(
                          icon: Icon(d.$1),
                          selectedIcon: Icon(d.$2),
                          label: Text(d.$3),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const VerticalDivider(width: 1),
          Expanded(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 280),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeInCubic,
              child: KeyedSubtree(key: ValueKey(index), child: _page(c)),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _syncTray() async {
    if (!mounted || _trayBusy) return;
    _trayBusy = true;
    try {
      final c = widget.controller;
      final closeToTray =
          c.settings.minimizeToTray && (c.trayAvailable || c.demo);
      try {
        await windowChannel.invokeMethod('setCloseToTray', closeToTray);
      } catch (_) {}
      final action = c.takeTrayAction();
      if (action == null) return;
      switch (action) {
        case 'show':
          try {
            await windowChannel.invokeMethod('show');
          } catch (_) {}
        case 'toggle':
          try {
            await windowChannel.invokeMethod('toggle');
          } catch (_) {}
        case 'start':
          await c.run((api) => api.start());
        case 'stop':
          await c.run((api) => api.stop());
        case 'browser':
          await c.run(
            (api) => api.launchBrowser(ephemeral: c.ephemeralBrowser),
          );
        case 'status':
          if (mounted) setState(() => index = 0);
        case 'quit':
          try {
            await windowChannel.invokeMethod('quit');
          } catch (_) {}
          await c.shutdown();
          try {
            await windowChannel.invokeMethod('exit');
          } catch (_) {}
      }
    } finally {
      _trayBusy = false;
    }
  }

  Widget _page(AppController c) {
    switch (index) {
      case 0:
        return DashboardPage(controller: c);
      case 1:
        return NetworkPage(controller: c);
      case 2:
        return TunnelsPage(controller: c);
      case 3:
        return TorrentsPage(controller: c);
      case 4:
        return MetricsPage(controller: c);
      case 5:
        return AddressbookPage(controller: c);
      case 6:
        return DirectoryPage(controller: c);
      case 7:
        return EepsitesPage(controller: c);
      case 8:
        return ServicesPage(controller: c);
      case 9:
        return BrowserPage(controller: c);
      case 10:
        return RouterPage(controller: c);
      case 11:
        return LogsPage(controller: c);
      default:
        return SettingsPage(controller: c);
    }
  }
}

String _natValue(dynamic raw) {
  final text = '${raw ?? ''}'.trim();
  if (text.isEmpty || text == 'null') return '—';
  return text;
}

String _natStamp(dynamic raw) {
  final text = _natValue(raw);
  if (text == '—' || text.startsWith('0001-')) return '—';
  return text;
}

String _shortVersion(String raw) {
  final line = raw.split('\n').first.trim();
  return line.isEmpty ? 'i2pd' : line;
}

class DashboardPage extends StatelessWidget {
  const DashboardPage({super.key, required this.controller});
  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final s = controller.status;
    final running = s.process.state == 'running';
    return PageFrame(
      title: 'Dashboard',
      actions: [
        FilterChip(
          key: const Key('ephemeral-toggle'),
          label: const Text('Ephemeral Session'),
          selected: controller.ephemeralBrowser,
          onSelected: controller.setEphemeralBrowser,
        ),
        const SizedBox(width: 8),
        FilledButton.icon(
          onPressed: () => controller.run(
            (api) => api.launchBrowser(ephemeral: controller.ephemeralBrowser),
          ),
          icon: const Icon(Icons.open_in_browser),
          label: const Text('Launch I2P Browser'),
        ),
      ],
      child: ListView(
        children: [
          if (controller.error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(
                controller.error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          HoverCard(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      StatusOrb(state: s.process.state, ready: s.router.ready),
                      const SizedBox(width: 20),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              running
                                  ? (s.router.ready
                                        ? 'Router ready'
                                        : 'Router starting')
                                  : 'Router ${s.process.state}',
                              style: Theme.of(context).textTheme.headlineSmall,
                            ),
                            const SizedBox(height: 6),
                            Text(
                              '${controller.reachabilityLabel.isEmpty ? s.router.netStatusText : controller.reachabilityLabel}  ·  ${_shortVersion(s.process.version.isEmpty ? s.router.version : s.process.version)}',
                            ),
                            if (controller
                                .reachabilityExplanation
                                .isNotEmpty) ...[
                              const SizedBox(height: 6),
                              Text(
                                controller.reachabilityExplanation,
                                key: const Key('reachability-explanation'),
                              ),
                            ],
                            if (controller.reachabilityDetail.isNotEmpty)
                              Text(
                                controller.reachabilityDetail,
                                key: const Key('reachability-detail'),
                              ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 8,
                              children: [
                                Chip(
                                  label: Text(
                                    'Interface ${s.config.ifname.isEmpty ? 'default route' : s.config.ifname}',
                                  ),
                                ),
                                Chip(
                                  label: Text(
                                    'PID ${s.process.pid == 0 ? '—' : s.process.pid}',
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      FilledButton(
                        onPressed: running
                            ? null
                            : () => controller.run((api) => api.start()),
                        child: const Text('Start'),
                      ),
                      OutlinedButton(
                        onPressed: running
                            ? () => controller.run((api) => api.stop())
                            : null,
                        child: const Text('Stop'),
                      ),
                      OutlinedButton(
                        onPressed: () => controller.run((api) => api.restart()),
                        child: const Text('Restart'),
                      ),
                      TextButton(
                        onPressed: () =>
                            controller.run((api) => api.graceful()),
                        child: const Text('Graceful shutdown'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Live bandwidth',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 8),
                  BandwidthChart(samples: s.history),
                  const SizedBox(height: 8),
                  Text(
                    'In ${formatRate(s.router.inboundBps)}    Out ${formatRate(s.router.outboundBps)}',
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          TunnelVisualizer(
            tunnels: controller.liveTunnels,
            history: controller.status.history,
            inboundBps: controller.status.router.inboundBps,
            outboundBps: controller.status.router.outboundBps,
            successRate: controller.status.router.tunnelSuccessRate,
          ),
          const SizedBox(height: 16),
          GridView.count(
            crossAxisCount: MediaQuery.sizeOf(context).width > 1100 ? 4 : 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 12,
            crossAxisSpacing: 12,
            childAspectRatio: 1.7,
            children: [
              MetricTile(
                label: 'Uptime',
                value: formatUptime(s.router.uptimeMs),
                icon: Icons.timer_outlined,
              ),
              MetricTile(
                label: 'Known peers',
                value: '${s.router.knownPeers}',
                icon: Icons.public,
              ),
              MetricTile(
                label: 'Tunnels',
                value: '${s.router.inboundTunnels + s.router.outboundTunnels}',
                icon: Icons.alt_route,
              ),
              MetricTile(
                label: 'Success rate',
                value: '${s.router.tunnelSuccessRate}%',
                icon: Icons.verified_outlined,
              ),
            ],
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              CopyChip(
                label: 'HTTP',
                value: s.proxies['http'] ?? '127.0.0.1:4444',
              ),
              CopyChip(
                label: 'SOCKS5',
                value: s.proxies['socks'] ?? '127.0.0.1:4447',
              ),
              CopyChip(
                label: 'SAM',
                value: s.proxies['sam'] ?? '127.0.0.1:7656',
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class NetworkPage extends StatefulWidget {
  const NetworkPage({super.key, required this.controller});
  final AppController controller;
  @override
  State<NetworkPage> createState() => _NetworkPageState();
}

class _NetworkPageState extends State<NetworkPage> {
  late AppRouterConfig cfg;
  final port = TextEditingController();
  final host = TextEditingController();
  final natGateway = TextEditingController();
  final address4 = TextEditingController();
  final address6 = TextEditingController();
  final bandwidth = TextEditingController();
  final share = TextEditingController();
  final reseed = TextEditingController();
  String ifname = '';
  String ifname4 = '';
  String ifname6 = '';

  @override
  void initState() {
    super.initState();
    _sync();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.controller.refreshDiagnostics(ifname);
    });
  }

  void _sync() {
    cfg = widget.controller.status.config;
    port.text = cfg.port;
    host.text = cfg.host;
    natGateway.text = widget.controller.settings.natpmpGateway;
    address4.text = cfg.address4;
    address6.text = cfg.address6;
    bandwidth.text = cfg.bandwidth;
    share.text = '${cfg.share}';
    reseed.text = cfg.reseedUrls;
    ifname = cfg.ifname;
    ifname4 = cfg.ifname4;
    ifname6 = cfg.ifname6;
  }

  Future<void> _applyPreset(String id) async {
    final msg = await widget.controller.applyPerfPreset(id);
    if (!mounted) return;
    setState(_sync);
    final messenger = ScaffoldMessenger.of(context);
    messenger.clearSnackBars();
    messenger.showSnackBar(SnackBar(content: Text(msg)));
  }

  String? _activePresetId() {
    final current = widget.controller.status.config;
    for (final preset in widget.controller.perfPresets) {
      final share = int.tryParse('${preset['share']}') ?? -1;
      if ('${preset['bandwidth']}' == current.bandwidth &&
          share == current.share &&
          preset['notransit'] == current.notransit &&
          preset['floodfill'] == current.floodfill) {
        return '${preset['id']}';
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final ifaces = widget.controller.interfaces;
    final route = widget.controller.route;
    final firewalled = widget.controller.diagnosticsStatus
        .toLowerCase()
        .contains('firewalled');
    final activePreset = _activePresetId();
    final natLabel = widget.controller.reachabilityLabel.isEmpty
        ? widget.controller.diagnosticsStatus
        : widget.controller.reachabilityLabel;
    return PageFrame(
      title: 'Network & Interface',
      actions: [
        OutlinedButton(
          key: const Key('recheck-route'),
          onPressed: widget.controller.routeChecking
              ? null
              : () async {
                  final msg = await widget.controller.refreshDiagnostics(
                    ifname,
                  );
                  if (!context.mounted) return;
                  final messenger = ScaffoldMessenger.of(context);
                  messenger.clearSnackBars();
                  messenger.showSnackBar(SnackBar(content: Text(msg)));
                },
          child: widget.controller.routeChecking
              ? const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    SizedBox(width: 8),
                    Text('Checking route'),
                  ],
                )
              : const Text('Recheck route'),
        ),
        const SizedBox(width: 8),
        FilledButton(
          onPressed: () async {
            cfg.port = port.text.trim();
            cfg.host = host.text.trim();
            cfg.address4 = address4.text.trim();
            cfg.address6 = address6.text.trim();
            cfg.bandwidth = bandwidth.text.trim();
            cfg.share = int.tryParse(share.text) ?? 100;
            cfg.reseedUrls = reseed.text.trim();
            cfg.ifname = ifname;
            cfg.ifname4 = ifname4;
            cfg.ifname6 = ifname6;
            await widget.controller.run((api) => api.putConfig(cfg));
            await widget.controller.refreshDiagnostics(ifname);
          },
          child: const Text('Save & restart'),
        ),
      ],
      child: ListView(
        key: const Key('network-list'),
        children: [
          Row(
            children: [
              Text(
                'Performance presets',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(width: 8),
              if (activePreset == null)
                const Chip(key: Key('perf-custom'), label: Text('Custom')),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (final preset in widget.controller.perfPresets)
                SizedBox(
                  width: 240,
                  child: HoverCard(
                    onTap: () => _applyPreset('${preset['id']}'),
                    child: Container(
                      key: activePreset == '${preset['id']}'
                          ? Key('perf-active-${preset['id']}')
                          : null,
                      decoration: BoxDecoration(
                        color: activePreset == '${preset['id']}'
                            ? Theme.of(context).colorScheme.primaryContainer
                                  .withValues(alpha: 0.55)
                            : null,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: activePreset == '${preset['id']}'
                              ? Theme.of(context).colorScheme.primary
                              : Colors.transparent,
                          width: 2,
                        ),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${preset['name']}',
                              key: Key('perf-${preset['id']}'),
                              style: Theme.of(context).textTheme.titleSmall,
                            ),
                            if (activePreset == '${preset['id']}')
                              Text(
                                'Active',
                                style: TextStyle(
                                  color: Theme.of(context).colorScheme.primary,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            const SizedBox(height: 6),
                            Text('${preset['summary'] ?? ''}'),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 16),
          Card(
            key: const Key('nat-card'),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'NAT / Reachability',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 8),
                  Text('Status: $natLabel', key: const Key('nat-status')),
                  if (widget.controller.reachabilityExplanation.isNotEmpty)
                    Text(
                      widget.controller.reachabilityExplanation,
                      key: const Key('nat-explanation'),
                    ),
                  if (widget.controller.reachabilityDetail.isNotEmpty)
                    Text(
                      widget.controller.reachabilityDetail,
                      key: const Key('nat-detail'),
                    ),
                  Text(
                    'Listening port: ${widget.controller.diagnosticsPort.isEmpty ? 'auto' : widget.controller.diagnosticsPort}',
                  ),
                  Text(
                    'UPnP: ${widget.controller.diagnosticsUpnp ? 'enabled' : 'disabled'}',
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    key: const Key('router-host'),
                    controller: host,
                    onChanged: (_) => setState(() {}),
                    decoration: const InputDecoration(
                      labelText: 'External host',
                      hintText: 'Optional public IPv4 (host in i2pd.conf)',
                    ),
                  ),
                  if (!widget.controller.settings.natpmp &&
                      host.text.trim().isNotEmpty)
                    const Padding(
                      padding: EdgeInsets.only(top: 8),
                      child: Text(
                        'External host is set manually. Auto-sync is off, so host, port, and nat stay as you saved them.',
                        key: Key('host-manual-hint'),
                      ),
                    ),
                  const SizedBox(height: 8),
                  SwitchListTile(
                    key: const Key('natpmp-toggle'),
                    contentPadding: EdgeInsets.zero,
                    title: const Text('VPN Port Forwarding (NAT-PMP)'),
                    subtitle: const Text(
                      'Auto-sync the public address from a NAT-PMP VPN. Off by default.',
                    ),
                    value: widget.controller.settings.natpmp,
                    onChanged: (value) async {
                      await widget.controller.setNatPMP(
                        value,
                        natGateway.text.trim(),
                      );
                      if (mounted) setState(() {});
                    },
                  ),
                  TextField(
                    key: const Key('natpmp-gateway'),
                    controller: natGateway,
                    decoration: const InputDecoration(
                      labelText: 'NAT-PMP gateway',
                      hintText: 'Blank uses the VPN gateway, such as 10.2.0.1',
                    ),
                  ),
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: FilledButton.tonal(
                      key: const Key('natpmp-sync'),
                      onPressed: widget.controller.settings.natpmp
                          ? () async {
                              await widget.controller.syncNatPMP(
                                natGateway.text.trim(),
                              );
                              if (mounted) setState(_sync);
                            }
                          : null,
                      child: const Text('Sync now'),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Resolved gateway: ${_natValue(widget.controller.natpmp['gatewayUsed'])}',
                    key: const Key('natpmp-resolved-gateway'),
                  ),
                  Text(
                    'Bound address: ${_natValue(widget.controller.natpmp['localIp'])}',
                    key: const Key('natpmp-bound'),
                  ),
                  Text(
                    'External IP: ${_natValue(widget.controller.natpmp['externalIp'])}',
                    key: const Key('natpmp-external'),
                  ),
                  Text(
                    'Mapped port: TCP ${widget.controller.natpmp['tcpPort'] ?? 0} / UDP ${widget.controller.natpmp['udpPort'] ?? 0}',
                    key: const Key('natpmp-mapped'),
                  ),
                  Text(
                    'Last renewal: ${_natStamp(widget.controller.natpmp['lastSync'])}',
                    key: const Key('natpmp-renewed'),
                  ),
                  if ('${widget.controller.natpmp['error'] ?? ''}'.isNotEmpty)
                    Text(
                      '${widget.controller.natpmp['error']}',
                      key: const Key('natpmp-error'),
                    ),
                  if (firewalled) ...[
                    const SizedBox(height: 8),
                    const Text(
                      'This router looks firewalled. Enable UPnP, forward the listening UDP/TCP port, or keep using introducers until inbound connectivity succeeds.',
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          if (route.isDefaultRoute && route.ifname.isNotEmpty)
            Card(
              key: const Key('route-ok'),
              color: Theme.of(context).colorScheme.primaryContainer,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  'Routed via ${route.routedVia.isEmpty ? route.ifname : route.routedVia}',
                ),
              ),
            ),
          if (route.isDefaultRoute && route.ifname.isNotEmpty)
            const SizedBox(height: 12),
          if (!route.isDefaultRoute && route.warning.isNotEmpty)
            Card(
              key: const Key('route-warning'),
              color: Theme.of(context).colorScheme.errorContainer,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(route.warning),
                    const SizedBox(height: 8),
                    for (final cmd in route.commands)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: CopyChip(label: 'cmd', value: cmd),
                      ),
                  ],
                ),
              ),
            ),
          if (!route.isDefaultRoute && route.warning.isNotEmpty)
            const SizedBox(height: 12),
          Card(
            key: const Key('route-summary'),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (widget.controller.routeChecking)
                    const LinearProgressIndicator(),
                  Text(
                    widget.controller.routeCheckedAt == null
                        ? 'Not checked yet'
                        : formatChecked(widget.controller.routeCheckedAt!),
                    key: const Key('route-checked'),
                  ),
                  Text(
                    'Interface ${route.ifname.isEmpty ? 'default route' : route.ifname}',
                  ),
                  Text('Source ${route.ipv4.isEmpty ? 'none' : route.ipv4}'),
                  Text(
                    route.routeLine.isEmpty ? 'Route pending' : route.routeLine,
                    key: const Key('route-line'),
                  ),
                  if (route.ruleLine.isNotEmpty) Text(route.ruleLine),
                  if (route.table.isNotEmpty) Text('Table ${route.table}'),
                  Text(
                    route.isDefaultRoute ? 'Verdict: OK' : 'Verdict: warning',
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                'Binding to a non-default VPN interface on Linux may also require policy routing (ip rule) so return traffic leaves through the same interface.',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ),
          ),
          const SizedBox(height: 12),
          ...ifaces.map((iface) {
            final selected = ifname == iface.name;
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: HoverCard(
                onTap: () => setState(() => ifname = iface.name),
                child: ListTile(
                  leading: Icon(
                    iface.up ? Icons.check_circle : Icons.pause_circle,
                    color: iface.up ? Colors.green : Colors.grey,
                  ),
                  title: Text(iface.name),
                  subtitle: Text(
                    iface.addresses.isEmpty
                        ? 'No addresses'
                        : iface.addresses.join('  ·  '),
                  ),
                  trailing: Wrap(
                    spacing: 6,
                    children: [
                      Chip(label: Text(iface.up ? 'UP' : 'DOWN')),
                      if (iface.loopback) const Chip(label: Text('loopback')),
                      if (iface.pointToPoint) const Chip(label: Text('p2p')),
                      if (selected) const Chip(label: Text('bound')),
                    ],
                  ),
                ),
              ),
            );
          }),
          const SizedBox(height: 8),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              _ifaceDropdown(
                'ifname',
                ifname,
                ifaces,
                (v) => setState(() => ifname = v),
              ),
              _ifaceDropdown(
                'ifname4',
                ifname4,
                ifaces,
                (v) => setState(() => ifname4 = v),
              ),
              _ifaceDropdown(
                'ifname6',
                ifname6,
                ifaces,
                (v) => setState(() => ifname6 = v),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: address4,
                  decoration: const InputDecoration(labelText: 'address4'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextField(
                  controller: address6,
                  decoration: const InputDecoration(labelText: 'address6'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextField(
                  controller: port,
                  decoration: const InputDecoration(labelText: 'port'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TextField(
                  key: const Key('bandwidth-field'),
                  controller: bandwidth,
                  decoration: const InputDecoration(
                    labelText: 'Bandwidth (L/O/P/X or KB/s)',
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextField(
                  controller: share,
                  decoration: const InputDecoration(labelText: 'Share ratio %'),
                ),
              ),
            ],
          ),
          SwitchListTile(
            title: const Text('IPv4'),
            value: cfg.ipv4,
            onChanged: (v) => setState(() => cfg.ipv4 = v),
          ),
          SwitchListTile(
            title: const Text('IPv6'),
            value: cfg.ipv6,
            onChanged: (v) => setState(() => cfg.ipv6 = v),
          ),
          SwitchListTile(
            title: const Text('NAT'),
            value: cfg.nat,
            onChanged: (v) => setState(() => cfg.nat = v),
          ),
          SwitchListTile(
            title: const Text('UPnP'),
            value: cfg.upnp,
            onChanged: (v) => setState(() => cfg.upnp = v),
          ),
          SwitchListTile(
            title: const Text('No transit'),
            value: cfg.notransit,
            onChanged: (v) => setState(() => cfg.notransit = v),
          ),
          SwitchListTile(
            title: const Text('Floodfill'),
            value: cfg.floodfill,
            onChanged: (v) => setState(() => cfg.floodfill = v),
          ),
          TextField(
            controller: reseed,
            decoration: const InputDecoration(labelText: 'Reseed URLs'),
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              onPressed: () => widget.controller.run((api) => api.reseed()),
              icon: const Icon(Icons.cloud_download_outlined),
              label: const Text('Reseed now'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _ifaceDropdown(
    String label,
    String value,
    List<HostInterface> ifaces,
    ValueChanged<String> onChanged,
  ) {
    return SizedBox(
      width: 220,
      child: DropdownButtonFormField<String>(
        initialValue: value.isEmpty ? '' : value,
        decoration: InputDecoration(labelText: label),
        items: [
          const DropdownMenuItem(value: '', child: Text('Default')),
          ...ifaces.map(
            (e) => DropdownMenuItem(value: e.name, child: Text(e.name)),
          ),
        ],
        onChanged: (v) {
          onChanged(v ?? '');
          if (label == 'ifname') {
            widget.controller.refreshDiagnostics(v ?? '');
          }
        },
      ),
    );
  }
}

class TunnelsPage extends StatefulWidget {
  const TunnelsPage({super.key, required this.controller});
  final AppController controller;

  @override
  State<TunnelsPage> createState() => _TunnelsPageState();
}

class _TunnelsPageState extends State<TunnelsPage> {
  final Map<String, bool> _pendingEnabled = {};

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    return PageFrame(
      title: 'Tunnels',
      actions: [
        FilledButton.icon(
          onPressed: () => _edit(context, TunnelEntry()),
          icon: const Icon(Icons.add),
          label: const Text('Add tunnel'),
        ),
      ],
      child: ListView(
        children: [
          Text(
            'One-click presets',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 6),
          const Text(
            'Apply turns a tunnel on, or off when it is already on. A disabled tunnel stays in this list and is left out of the file i2pd loads until you enable it again.',
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (final preset in controller.tunnelPresets)
                SizedBox(
                  width: 250,
                  child: Card(
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${preset['name']}',
                            key: Key('tunnel-preset-${preset['id']}'),
                            style: Theme.of(context).textTheme.titleSmall,
                          ),
                          const SizedBox(height: 6),
                          Text('${preset['description'] ?? ''}'),
                          const SizedBox(height: 10),
                          Text(
                            _presetState(preset),
                            key: Key('preset-state-${preset['id']}'),
                          ),
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 8,
                            children: [
                              FilledButton(
                                key: Key('apply-preset-${preset['id']}'),
                                onPressed: () async {
                                  final msg = await controller
                                      .applyTunnelPreset(preset);
                                  _showFeedback(msg);
                                },
                                child: const Text('Apply'),
                              ),
                              if (preset['tunnel'] is Map)
                                OutlinedButton(
                                  onPressed: () => _edit(
                                    context,
                                    TunnelEntry.fromJson(
                                      Map<String, dynamic>.from(
                                        preset['tunnel'] as Map,
                                      ),
                                    ),
                                  ),
                                  child: const Text('Prefill'),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 18),
          if (controller.tunnels.isEmpty)
            const Text(
              'No custom tunnels yet. Built-in HTTP and SOCKS proxies live under Services.',
            ),
          for (final t in controller.tunnels)
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(8, 8, 8, 4),
                  child: Column(
                    children: [
                      ListTile(
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        minVerticalPadding: 12,
                        title: Text('${t.name}  ·  ${t.type}'),
                        subtitle: Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text(
                            [
                              t.destination,
                              t.host,
                              t.port,
                              t.keys,
                            ].where((e) => e.isNotEmpty).join('  ·  '),
                          ),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12, 0, 8, 8),
                        child: Row(
                          children: [
                            Text(
                              t.enabled ? 'Enabled' : 'Disabled',
                              key: Key('tunnel-state-${t.name}'),
                            ),
                            Switch(
                              key: Key('tunnel-enabled-${t.name}'),
                              value: _pendingEnabled[t.name] ?? t.enabled,
                              onChanged: (value) => setState(
                                () => _pendingEnabled[t.name] = value,
                              ),
                            ),
                            const Spacer(),
                            FilledButton(
                              key: Key('apply-tunnel-${t.name}'),
                              onPressed: () async {
                                final enabled =
                                    _pendingEnabled[t.name] ?? t.enabled;
                                final msg = await controller.setTunnelEnabled(
                                  t,
                                  enabled,
                                );
                                if (mounted) {
                                  setState(
                                    () => _pendingEnabled.remove(t.name),
                                  );
                                }
                                _showFeedback(msg);
                              },
                              child: const Text('Apply'),
                            ),
                            IconButton(
                              onPressed: () => _edit(context, t),
                              icon: const Icon(Icons.edit_outlined),
                            ),
                            IconButton(
                              onPressed: () => controller.run(
                                (api) => api.deleteTunnel(t.name),
                              ),
                              icon: const Icon(Icons.delete_outline),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  void _showFeedback(String message) {
    if (!mounted || message.isEmpty) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.clearSnackBars();
    messenger.showSnackBar(SnackBar(content: Text(message)));
  }

  String _presetState(Map<String, dynamic> preset) {
    final raw = preset['tunnel'];
    if (raw is! Map) {
      return widget.controller.status.config.sam.enabled
          ? 'SAM is enabled'
          : 'SAM is disabled';
    }
    final name = '${raw['name'] ?? ''}';
    for (final tunnel in widget.controller.tunnels) {
      if (tunnel.name == name) {
        return tunnel.enabled ? 'Enabled' : 'Disabled';
      }
    }
    return 'Not installed';
  }

  Future<void> _edit(BuildContext context, TunnelEntry tunnel) async {
    final controller = widget.controller;
    final name = TextEditingController(text: tunnel.name);
    final type = ValueNotifier(tunnel.type);
    final port = TextEditingController(text: tunnel.port);
    final dest = TextEditingController(text: tunnel.destination);
    final host = TextEditingController(
      text: tunnel.host.isEmpty ? '127.0.0.1' : tunnel.host,
    );
    final keys = TextEditingController(text: tunnel.keys);
    final inLen = TextEditingController(
      text: tunnel.inboundLength.isEmpty ? '3' : tunnel.inboundLength,
    );
    final outLen = TextEditingController(
      text: tunnel.outboundLength.isEmpty ? '3' : tunnel.outboundLength,
    );
    final inQty = TextEditingController(
      text: tunnel.inboundQuantity.isEmpty ? '5' : tunnel.inboundQuantity,
    );
    final outQty = TextEditingController(
      text: tunnel.outboundQuantity.isEmpty ? '5' : tunnel.outboundQuantity,
    );
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tunnel.name.isEmpty ? 'Add tunnel' : 'Edit tunnel'),
        content: SizedBox(
          width: 460,
          child: SingleChildScrollView(
            child: Column(
              children: [
                TextField(
                  controller: name,
                  decoration: const InputDecoration(labelText: 'Name'),
                ),
                const SizedBox(height: 8),
                ValueListenableBuilder(
                  valueListenable: type,
                  builder: (_, value, _) => DropdownButtonFormField<String>(
                    initialValue: value,
                    items: const [
                      DropdownMenuItem(value: 'client', child: Text('client')),
                      DropdownMenuItem(value: 'server', child: Text('server')),
                      DropdownMenuItem(value: 'http', child: Text('http')),
                      DropdownMenuItem(value: 'irc', child: Text('irc')),
                      DropdownMenuItem(value: 'socks', child: Text('socks')),
                      DropdownMenuItem(
                        value: 'httpproxy',
                        child: Text('httpproxy'),
                      ),
                      DropdownMenuItem(
                        value: 'udpclient',
                        child: Text('udpclient'),
                      ),
                      DropdownMenuItem(
                        value: 'udpserver',
                        child: Text('udpserver'),
                      ),
                    ],
                    onChanged: (v) => type.value = v ?? 'client',
                  ),
                ),
                TextField(
                  controller: port,
                  decoration: const InputDecoration(labelText: 'Port'),
                ),
                TextField(
                  controller: dest,
                  decoration: const InputDecoration(
                    labelText: 'Destination (.i2p / b32)',
                  ),
                ),
                TextField(
                  controller: host,
                  decoration: const InputDecoration(labelText: 'Host'),
                ),
                TextField(
                  controller: keys,
                  decoration: const InputDecoration(labelText: 'Keys file'),
                ),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: inLen,
                        decoration: const InputDecoration(labelText: 'In hops'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: outLen,
                        decoration: const InputDecoration(
                          labelText: 'Out hops',
                        ),
                      ),
                    ),
                  ],
                ),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: inQty,
                        decoration: const InputDecoration(
                          labelText: 'In quantity',
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: outQty,
                        decoration: const InputDecoration(
                          labelText: 'Out quantity',
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (saved == true) {
      final entry = TunnelEntry(
        name: name.text.trim(),
        type: type.value,
        port: port.text.trim(),
        destination: dest.text.trim(),
        host: host.text.trim(),
        address: '127.0.0.1',
        keys: keys.text.trim(),
        inboundLength: inLen.text.trim(),
        outboundLength: outLen.text.trim(),
        inboundQuantity: inQty.text.trim(),
        outboundQuantity: outQty.text.trim(),
        enabled: tunnel.enabled,
      );
      final exists = controller.tunnels.any(
        (e) => e.name == tunnel.name && tunnel.name.isNotEmpty,
      );
      await controller.run(
        (api) => exists ? api.updateTunnel(entry) : api.addTunnel(entry),
      );
    }
  }
}

class AddressbookPage extends StatefulWidget {
  const AddressbookPage({super.key, required this.controller});
  final AppController controller;
  @override
  State<AddressbookPage> createState() => _AddressbookPageState();
}

class _AddressbookPageState extends State<AddressbookPage> {
  final query = TextEditingController();
  final host = TextEditingController();
  final dest = TextEditingController();
  final subs = TextEditingController();

  @override
  void initState() {
    super.initState();
    subs.text = widget.controller.status.config.addressbookSubscriptions;
  }

  Future<void> _confirmDelete(AddressEntry entry) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete addressbook entry'),
        content: Text(
          'Remove ${entry.host} from the addressbook? This cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const Key('confirm-delete-host'),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await widget.controller.deleteHost(entry.host);
    }
  }

  @override
  Widget build(BuildContext context) {
    return PageFrame(
      title: 'Addressbook',
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  key: const Key('addressbook-search'),
                  controller: query,
                  decoration: const InputDecoration(
                    labelText: 'Search .i2p hosts',
                  ),
                  onChanged: widget.controller.filterHosts,
                  onSubmitted: widget.controller.filterHosts,
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(
                key: const Key('addressbook-search-button'),
                onPressed: () => widget.controller.filterHosts(query.text),
                child: const Text('Search'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: host,
                  decoration: const InputDecoration(labelText: 'Host'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: dest,
                  decoration: const InputDecoration(labelText: 'Destination'),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(
                onPressed: () => widget.controller.run(
                  (api) => api.addHost(host.text, dest.text),
                ),
                child: const Text('Add'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          TextField(
            controller: subs,
            decoration: const InputDecoration(
              labelText: 'Subscription URLs, comma separated',
            ),
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: () => widget.controller.run(
                (api) => api.saveSubscriptions(
                  widget.controller.status.config.addressbookDefaultUrl,
                  subs.text
                      .split(',')
                      .map((e) => e.trim())
                      .where((e) => e.isNotEmpty)
                      .toList(),
                ),
              ),
              child: const Text('Save subscriptions'),
            ),
          ),
          Expanded(
            child: ListView(
              children: widget.controller.visibleHosts
                  .map(
                    (e) => ListTile(
                      title: Text(e.host),
                      subtitle: Text(
                        e.destination,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      trailing: Wrap(
                        children: [
                          IconButton(
                            tooltip: 'Open in I2P browser',
                            onPressed: () => widget.controller.run(
                              (api) =>
                                  api.launchBrowser(url: 'http://${e.host}/'),
                            ),
                            icon: const Icon(Icons.open_in_browser),
                          ),
                          IconButton(
                            key: Key('delete-${e.host}'),
                            tooltip: 'Delete ${e.host}',
                            onPressed: () => _confirmDelete(e),
                            icon: const Icon(Icons.delete_outline),
                          ),
                        ],
                      ),
                    ),
                  )
                  .toList(),
            ),
          ),
        ],
      ),
    );
  }
}

class ServicesPage extends StatefulWidget {
  const ServicesPage({super.key, required this.controller});
  final AppController controller;
  @override
  State<ServicesPage> createState() => _ServicesPageState();
}

class _ServicesPageState extends State<ServicesPage> {
  late AppRouterConfig cfg;
  final httpOut = TextEditingController();
  final socksOut = TextEditingController();

  @override
  void initState() {
    super.initState();
    cfg = widget.controller.status.config;
    httpOut.text = cfg.httpOutproxy;
    socksOut.text = cfg.socksOutproxy;
  }

  @override
  Widget build(BuildContext context) {
    return PageFrame(
      title: 'Services & Bridges',
      actions: [
        FilledButton(
          onPressed: () {
            cfg.httpOutproxy = httpOut.text.trim();
            cfg.socksOutproxy = socksOut.text.trim();
            widget.controller.run((api) => api.putConfig(cfg));
          },
          child: const Text('Save & restart'),
        ),
      ],
      child: ListView(
        children: [
          _svc('HTTP proxy', cfg.httpproxy),
          _svc('SOCKS5 proxy', cfg.socksproxy),
          _svc('SAM v3', cfg.sam),
          _svc('I2CP', cfg.i2cp),
          _svc('BOB', cfg.bob),
          _svc('I2PControl', cfg.i2pcontrol),
          _svc('Web console', cfg.webconsole),
          TextField(
            controller: httpOut,
            decoration: const InputDecoration(
              labelText: 'HTTP outproxy (optional clearnet fallback)',
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: socksOut,
            decoration: const InputDecoration(labelText: 'SOCKS outproxy'),
          ),
          SwitchListTile(
            title: const Text('Enable SOCKS outproxy'),
            value: cfg.socksOutproxyEnabled,
            onChanged: (v) => setState(() => cfg.socksOutproxyEnabled = v),
          ),
        ],
      ),
    );
  }

  Widget _svc(String label, ServiceConfig svc) {
    return SwitchListTile(
      title: Text(label),
      subtitle: Text('127.0.0.1:${svc.port}'),
      value: svc.enabled,
      onChanged: (v) => setState(() => svc.enabled = v),
      secondary: IconButton(
        icon: const Icon(Icons.copy),
        onPressed: () =>
            Clipboard.setData(ClipboardData(text: '127.0.0.1:${svc.port}')),
      ),
    );
  }
}

class BrowserPage extends StatefulWidget {
  const BrowserPage({super.key, required this.controller});
  final AppController controller;
  @override
  State<BrowserPage> createState() => _BrowserPageState();
}

class _BrowserPageState extends State<BrowserPage> {
  String? health;
  String selected = '';

  @override
  Widget build(BuildContext context) {
    final browsers = widget.controller.browsers;
    final pac = widget.controller.status.proxies['pac'] ?? '';
    return PageFrame(
      title: 'Browser & Proxies',
      actions: [
        FilterChip(
          label: const Text('Ephemeral Session'),
          selected: widget.controller.ephemeralBrowser,
          onSelected: widget.controller.setEphemeralBrowser,
        ),
        const SizedBox(width: 8),
        OutlinedButton(
          onPressed: () => widget.controller.run(
            (api) => api.launchBrowser(browserId: selected, ephemeral: true),
          ),
          child: const Text('Launch ephemeral'),
        ),
        const SizedBox(width: 8),
        FilledButton.icon(
          onPressed: () => widget.controller.run(
            (api) => api.launchBrowser(
              browserId: selected,
              ephemeral: widget.controller.ephemeralBrowser,
            ),
          ),
          icon: const Icon(Icons.open_in_browser),
          label: const Text('Launch I2P Browser'),
        ),
      ],
      child: ListView(
        children: [
          const Text(
            'Launches an isolated profile that sends traffic through the local I2P HTTP proxy. Firefox-family browsers get a leak-resistant user.js; Chromium-family browsers get a dedicated user-data-dir and proxy flags.',
          ),
          const SizedBox(height: 12),
          if (browsers.isEmpty)
            const Text(
              'No supported browser detected. Install Firefox, LibreWolf, Floorp, Brave, or Chromium (including Flatpak).',
            ),
          ...browsers.map((b) {
            final current = selected.isEmpty && browsers.isNotEmpty
                ? browsers.first.id
                : selected;
            return ListTile(
              leading: Icon(
                current == b.id
                    ? Icons.radio_button_checked
                    : Icons.radio_button_off,
              ),
              title: Text(b.name),
              subtitle: Text(b.kind),
              onTap: () => setState(() => selected = b.id),
            );
          }),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            children: [
              CopyChip(
                label: 'HTTP proxy',
                value:
                    widget.controller.status.proxies['http'] ??
                    '127.0.0.1:4444',
              ),
              CopyChip(
                label: 'SOCKS5',
                value:
                    widget.controller.status.proxies['socks'] ??
                    '127.0.0.1:4447',
              ),
              if (pac.isNotEmpty) CopyChip(label: 'PAC', value: pac),
            ],
          ),
          const SizedBox(height: 12),
          OutlinedButton(
            onPressed: () async {
              final api = widget.controller.api;
              if (api == null) return;
              final result = await api.proxyHealth();
              setState(() => health = '${result['message']}');
            },
            child: const Text('Proxy health check'),
          ),
          if (health != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(health!),
            ),
        ],
      ),
    );
  }
}

class RouterPage extends StatefulWidget {
  const RouterPage({super.key, required this.controller});
  final AppController controller;
  @override
  State<RouterPage> createState() => _RouterPageState();
}

class _RouterPageState extends State<RouterPage> {
  final rawConf = TextEditingController();
  final rawTun = TextEditingController();
  bool loaded = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final api = widget.controller.api;
    if (api == null) return;
    rawConf.text = await api.rawConfig();
    rawTun.text = await api.rawTunnels();
    setState(() => loaded = true);
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.controller.status;
    return PageFrame(
      title: 'Router & NetDB',
      child: ListView(
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              MetricTile(
                label: 'Active peers',
                value: '${s.router.activePeers}',
              ),
              MetricTile(label: 'Floodfills', value: '${s.router.floodfills}'),
              MetricTile(
                label: 'Inbound tunnels',
                value: '${s.router.inboundTunnels}',
              ),
              MetricTile(
                label: 'Outbound tunnels',
                value: '${s.router.outboundTunnels}',
              ),
              MetricTile(
                label: 'Participating',
                value: '${s.router.participatingTunnels}',
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text('Network state: ${s.router.netStatusText}'),
          Text('I2PControl: ${s.controlOk ? 'connected' : s.controlErr}'),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            children: [
              OutlinedButton(
                onPressed: () =>
                    widget.controller.run((api) => api.openDir('config')),
                child: const Text('Open config directory'),
              ),
              OutlinedButton(
                onPressed: () =>
                    widget.controller.run((api) => api.openDir('data')),
                child: const Text('Open data directory'),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Text('Raw i2pd.conf', style: Theme.of(context).textTheme.titleMedium),
          TextField(controller: rawConf, maxLines: 12, enabled: loaded),
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton(
              onPressed: () => widget.controller.run(
                (api) => api.saveRawConfig(rawConf.text),
              ),
              child: const Text('Save raw config'),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'Raw tunnels.conf',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          TextField(controller: rawTun, maxLines: 10, enabled: loaded),
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton(
              onPressed: () => widget.controller.run(
                (api) => api.saveRawTunnels(rawTun.text),
              ),
              child: const Text('Save raw tunnels'),
            ),
          ),
        ],
      ),
    );
  }
}

class LogsPage extends StatefulWidget {
  const LogsPage({super.key, required this.controller});
  final AppController controller;
  @override
  State<LogsPage> createState() => _LogsPageState();
}

class _LogsPageState extends State<LogsPage> {
  final query = TextEditingController();
  String level = 'all';
  String _lastLogs = '';

  @override
  void initState() {
    super.initState();
    _lastLogs = _logText();
    widget.controller.addListener(_onLogs);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onLogs);
    query.dispose();
    super.dispose();
  }

  String _logText() =>
      widget.controller.logs.map((line) => line.raw).join('\n');

  void _onLogs() {
    final next = _logText();
    if (next == _lastLogs || !mounted) return;
    _lastLogs = next;
    setState(() {});
  }

  Future<void> _copyLogs() async {
    var text = _logText();
    final api = widget.controller.api;
    if (api != null) {
      try {
        final exported = await api.exportLogs();
        if (exported.trim().isNotEmpty) text = exported;
      } catch (_) {}
    }
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('Logs copied')));
  }

  @override
  Widget build(BuildContext context) {
    return PageFrame(
      title: 'Logs & Raw Config',
      actions: [
        OutlinedButton(
          key: const Key('log-export'),
          onPressed: _copyLogs,
          child: const Text('Export / copy'),
        ),
        const SizedBox(width: 8),
        OutlinedButton(
          onPressed: () => widget.controller.run((api) => api.clearLogs()),
          child: const Text('Clear'),
        ),
      ],
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: query,
                  decoration: const InputDecoration(labelText: 'Search logs'),
                  onSubmitted: (_) => widget.controller.refreshLogs(
                    level: level == 'all' ? '' : level,
                    q: query.text,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              DropdownButton<String>(
                value: level,
                items: const [
                  DropdownMenuItem(value: 'all', child: Text('all')),
                  DropdownMenuItem(value: 'debug', child: Text('debug')),
                  DropdownMenuItem(value: 'info', child: Text('info')),
                  DropdownMenuItem(value: 'warn', child: Text('warn')),
                  DropdownMenuItem(value: 'error', child: Text('error')),
                ],
                onChanged: (v) {
                  setState(() => level = v ?? 'all');
                  widget.controller.refreshLogs(
                    level: level == 'all' ? '' : level,
                    q: query.text,
                  );
                },
              ),
            ],
          ),
          const SizedBox(height: 12),
          Expanded(
            child: Card(
              child: SelectionArea(
                key: const Key('log-selection'),
                child: ListView.builder(
                  padding: const EdgeInsets.all(12),
                  itemCount: widget.controller.logs.length,
                  itemBuilder: (context, i) {
                    final line = widget.controller.logs[i];
                    final color = switch (line.level) {
                      'error' => Colors.redAccent,
                      'warn' => Colors.orange,
                      'debug' => Colors.blueGrey,
                      _ => Theme.of(context).colorScheme.onSurface,
                    };
                    return Text(
                      line.raw,
                      style: TextStyle(
                        fontFamily: 'monospace',
                        color: color,
                        fontSize: 12,
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
