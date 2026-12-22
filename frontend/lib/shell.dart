import 'package:material_ui/material_ui.dart';

import 'addressbook_page.dart';
import 'app_controller.dart';
import 'app_nav.dart';
import 'contrast.dart';
import 'dashboard_page.dart';
import 'eepsites_page.dart';
import 'logs_page.dart';
import 'main.dart';
import 'metrics_page.dart';
import 'models.dart';
import 'settings_page.dart';
import 'torrents_page.dart';
import 'tunnels_page.dart';
import 'widgets.dart';

class _NavItem {
  const _NavItem(this.id, this.icon, this.selectedIcon, this.label);
  final String id;
  final IconData icon;
  final IconData selectedIcon;
  final String label;
}

class AppShell extends StatefulWidget {
  const AppShell({super.key, required this.controller});
  final AppController controller;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  String page = 'dashboard';
  bool _trayBusy = false;
  bool _focusRawTunnels = false;

  static const _groups = <(String, List<_NavItem>)>[
    (
      'OVERVIEW',
      [
        _NavItem(
          'dashboard',
          Icons.dashboard_outlined,
          Icons.dashboard,
          'Dashboard',
        ),
        _NavItem(
          'metrics',
          Icons.bar_chart_outlined,
          Icons.bar_chart,
          'Metrics',
        ),
        _NavItem('logs', Icons.article_outlined, Icons.article, 'Logs'),
      ],
    ),
    (
      'ROUTING',
      [
        _NavItem('network', Icons.lan_outlined, Icons.lan, 'Network'),
        _NavItem(
          'tunnels',
          Icons.alt_route_outlined,
          Icons.alt_route,
          'Tunnels',
        ),
        _NavItem('services', Icons.hub_outlined, Icons.hub, 'Services'),
        _NavItem('router', Icons.dns_outlined, Icons.dns, 'Router'),
      ],
    ),
    (
      'BROWSE',
      [
        _NavItem(
          'browser',
          Icons.travel_explore_outlined,
          Icons.travel_explore,
          'Browser',
        ),
        _NavItem(
          'addressbook',
          Icons.menu_book_outlined,
          Icons.menu_book,
          'Addressbook',
        ),
        _NavItem(
          'directory',
          Icons.explore_outlined,
          Icons.explore,
          'Directory',
        ),
      ],
    ),
    (
      'HOST & SHARE',
      [
        _NavItem(
          'torrents',
          Icons.download_outlined,
          Icons.download,
          'Torrents',
        ),
        _NavItem(
          'eepsites',
          Icons.language_outlined,
          Icons.language,
          'Eepsites',
        ),
      ],
    ),
  ];

  void _open(String id) {
    setState(() => page = id);
    if (id == 'network') {
      widget.controller.refreshDiagnostics(
        widget.controller.status.config.ifname,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    if (c.connecting) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncTray());
    final extended = MediaQuery.sizeOf(context).width > 1180;
    return AppNav(
      open: _open,
      current: page,
      child: Scaffold(
        body: Row(
          children: [
            SizedBox(
              width: extended ? 236 : 84,
              child: _Sidebar(
                controller: c,
                page: page,
                extended: extended,
                groups: _groups,
                onOpen: _open,
              ),
            ),
            const VerticalDivider(width: 1),
            Expanded(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 280),
                switchInCurve: Curves.easeOutCubic,
                switchOutCurve: Curves.easeInCubic,
                child: KeyedSubtree(key: ValueKey(page), child: _page(c)),
              ),
            ),
          ],
        ),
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
          if (mounted) setState(() => page = 'dashboard');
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
    switch (page) {
      case 'dashboard':
        return DashboardPage(controller: c);
      case 'network':
        return NetworkPage(controller: c);
      case 'tunnels':
        return TunnelsPage(
          controller: c,
          onOpenRawTunnels: () => setState(() {
            page = 'router';
            _focusRawTunnels = true;
          }),
        );
      case 'torrents':
        return TorrentsPage(controller: c);
      case 'metrics':
        return MetricsPage(controller: c);
      case 'addressbook':
        return AddressbookPage(controller: c);
      case 'directory':
        return AddressbookPage(controller: c, initialDirectory: true);
      case 'eepsites':
        return EepsitesPage(controller: c);
      case 'services':
        return SettingsPage(controller: c, focusServices: true);
      case 'browser':
        return BrowserPage(controller: c);
      case 'router':
        return RouterPage(
          controller: c,
          focusRawTunnels: _focusRawTunnels,
          onRawTunnelsFocused: () {
            if (_focusRawTunnels) {
              setState(() => _focusRawTunnels = false);
            }
          },
        );
      case 'logs':
        return LogsPage(controller: c);
      default:
        return SettingsPage(controller: c);
    }
  }
}

class _Sidebar extends StatelessWidget {
  const _Sidebar({
    required this.controller,
    required this.page,
    required this.extended,
    required this.groups,
    required this.onOpen,
  });
  final AppController controller;
  final String page;
  final bool extended;
  final List<(String, List<_NavItem>)> groups;
  final void Function(String id) onOpen;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final s = controller.status;
    final running = s.process.state == 'running';
    final ready = running && s.router.ready;
    return ColoredBox(
      color: scheme.surfaceContainerLowest,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 18, 16, 12),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 16,
                  backgroundColor: scheme.primary,
                  child: Icon(
                    Icons.shield,
                    key: const Key('sidebar-shield'),
                    size: 18,
                    color: scheme.onPrimary,
                  ),
                ),
                if (extended) ...[
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'I2P Desktop',
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                ],
              ],
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              children: [
                for (final group in groups) ...[
                  if (extended)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(10, 12, 10, 6),
                      child: Text(
                        group.$1,
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          letterSpacing: 0.8,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  for (final item in group.$2)
                    _NavTile(
                      item: item,
                      selected:
                          page == item.id ||
                          (item.id == 'settings' && page == 'settings'),
                      extended: extended,
                      badge: _badge(item.id),
                      onTap: () => onOpen(item.id),
                    ),
                ],
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
            child: _NavTile(
              item: const _NavItem(
                'settings',
                Icons.settings_outlined,
                Icons.settings,
                'Settings',
              ),
              selected: page == 'settings' || page == 'services',
              extended: extended,
              onTap: () => onOpen('settings'),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 14),
            child: Container(
              key: const Key('sidebar-status-footer'),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerLow,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        key: const Key('sidebar-ready-dot'),
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          color: ready
                              ? ContrastPalette.okDot(context)
                              : ContrastPalette.idleDot(context),
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          ready
                              ? 'Router ready'
                              : (running
                                    ? 'Router starting'
                                    : 'Router ${s.process.state}'),
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.labelLarge,
                        ),
                      ),
                      if (extended)
                        Text(
                          'up ${formatUptime(s.router.uptimeMs)}',
                          style: Theme.of(context).textTheme.labelSmall,
                        ),
                    ],
                  ),
                  if (extended) ...[
                    const SizedBox(height: 6),
                    Text(
                      '${formatRate(s.router.inboundBps)}  ·  ${formatRate(s.router.outboundBps)}',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    Text(
                      'via ${s.config.ifname.isEmpty ? 'default route' : s.config.ifname}',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                  Align(
                    alignment: Alignment.centerRight,
                    child: IconButton(
                      key: const Key('sidebar-theme-toggle'),
                      tooltip: 'Theme',
                      onPressed: () {
                        final next = switch (controller.themeMode) {
                          ThemeMode.system => ThemeMode.light,
                          ThemeMode.light => ThemeMode.dark,
                          ThemeMode.dark => ThemeMode.system,
                        };
                        controller.setTheme(next);
                      },
                      icon: Icon(switch (controller.themeMode) {
                        ThemeMode.light => Icons.light_mode,
                        ThemeMode.dark => Icons.dark_mode,
                        ThemeMode.system => Icons.brightness_auto,
                      }),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  String? _badge(String id) {
    if (id == 'logs') {
      final n = controller.logAlertCount;
      return n == 0 ? null : '$n';
    }
    if (id == 'torrents') {
      final n = controller.activeTorrentCount;
      return n == 0 ? null : '$n';
    }
    if (id == 'eepsites') {
      final n = controller.eepsites.length;
      return n == 0 ? null : '$n';
    }
    return null;
  }
}

class _NavTile extends StatelessWidget {
  const _NavTile({
    required this.item,
    required this.selected,
    required this.extended,
    required this.onTap,
    this.badge,
  });
  final _NavItem item;
  final bool selected;
  final bool extended;
  final VoidCallback onTap;
  final String? badge;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Material(
        color: selected ? scheme.primaryContainer : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          key: Key('nav-${item.id}'),
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: extended ? 10 : 0,
              vertical: 8,
            ),
            child: Row(
              mainAxisAlignment: extended
                  ? MainAxisAlignment.start
                  : MainAxisAlignment.center,
              children: [
                Icon(selected ? item.selectedIcon : item.icon, size: 20),
                if (extended) ...[
                  const SizedBox(width: 10),
                  Expanded(child: Text(item.label)),
                  if (badge != null)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: scheme.secondaryContainer,
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: Text(
                        badge!,
                        style: Theme.of(context).textTheme.labelSmall,
                      ),
                    ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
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
    cfg = AppRouterConfig.fromJson(widget.controller.status.config.toJson());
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

  bool get _dirty {
    final saved = widget.controller.status.config;
    return port.text.trim() != saved.port ||
        host.text.trim() != saved.host ||
        address4.text.trim() != saved.address4 ||
        address6.text.trim() != saved.address6 ||
        bandwidth.text.trim() != saved.bandwidth ||
        (int.tryParse(share.text) ?? 100) != saved.share ||
        reseed.text.trim() != saved.reseedUrls ||
        ifname != saved.ifname ||
        ifname4 != saved.ifname4 ||
        ifname6 != saved.ifname6 ||
        cfg.ipv4 != saved.ipv4 ||
        cfg.ipv6 != saved.ipv6 ||
        cfg.nat != saved.nat ||
        cfg.upnp != saved.upnp ||
        cfg.notransit != saved.notransit ||
        cfg.floodfill != saved.floodfill;
  }

  Future<void> _save() async {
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
    if (widget.controller.demo) {
      final saved = widget.controller.status.config;
      final next = AppRouterConfig.fromJson(cfg.toJson());
      saved.ifname = next.ifname;
      saved.ifname4 = next.ifname4;
      saved.ifname6 = next.ifname6;
      saved.address4 = next.address4;
      saved.address6 = next.address6;
      saved.port = next.port;
      saved.host = next.host;
      saved.ipv4 = next.ipv4;
      saved.ipv6 = next.ipv6;
      saved.nat = next.nat;
      saved.notransit = next.notransit;
      saved.floodfill = next.floodfill;
      saved.bandwidth = next.bandwidth;
      saved.share = next.share;
      saved.upnp = next.upnp;
      saved.reseedUrls = next.reseedUrls;
      widget.controller.markChanged();
      if (mounted) setState(_sync);
      return;
    }
    await widget.controller.run((api) => api.putConfig(cfg));
    await widget.controller.refreshDiagnostics(ifname);
    if (mounted) setState(_sync);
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
      title: 'Network',
      subtitle: 'Interface binding, NAT reachability, and performance presets.',
      banner: _dirty
          ? UnsavedChangesBanner(
              message: 'Unsaved network changes. Saving restarts the router.',
              onDiscard: () => setState(_sync),
              onSave: _save,
            )
          : null,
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
        FilledButton(onPressed: _save, child: const Text('Save & restart')),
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
                    color: iface.up
                        ? ContrastPalette.okDot(context)
                        : ContrastPalette.idleDot(context),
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
                  key: const Key('address4-field'),
                  controller: address4,
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(labelText: 'IPv4 address'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextField(
                  controller: address6,
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(labelText: 'IPv6 address'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextField(
                  controller: port,
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(
                    labelText: 'Listening port',
                  ),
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
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(
                    labelText: 'Bandwidth (L/O/P/X or KB/s)',
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextField(
                  controller: share,
                  onChanged: (_) => setState(() {}),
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
            onChanged: (_) => setState(() {}),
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
        decoration: InputDecoration(
          labelText: switch (label) {
            'ifname' => 'Interface',
            'ifname4' => 'IPv4 interface',
            'ifname6' => 'IPv6 interface',
            _ => label,
          },
        ),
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
      title: 'Browser',
      subtitle:
          'Launch an isolated I2P browser profile and copy the local proxies.',
      actions: [
        StatusPill(
          label: widget.controller.ephemeralBrowser
              ? 'Ephemeral sessions on'
              : 'Ephemeral sessions off',
          ok: widget.controller.ephemeralBrowser,
        ),
        TextButton(
          onPressed: () => AppNav.go(context, 'settings'),
          child: const Text('Change in Settings'),
        ),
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
  const RouterPage({
    super.key,
    required this.controller,
    this.focusRawTunnels = false,
    this.onRawTunnelsFocused,
  });
  final AppController controller;
  final bool focusRawTunnels;
  final VoidCallback? onRawTunnelsFocused;
  @override
  State<RouterPage> createState() => _RouterPageState();
}

class _RouterPageState extends State<RouterPage> {
  final rawConf = TextEditingController();
  final rawTun = TextEditingController();
  final rawTunKey = GlobalKey();
  bool loaded = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant RouterPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.focusRawTunnels) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _focusRaw());
    }
  }

  void _focusRaw() {
    final ctx = rawTunKey.currentContext;
    if (ctx != null) {
      Scrollable.ensureVisible(
        ctx,
        duration: const Duration(milliseconds: 250),
      );
    }
    widget.onRawTunnelsFocused?.call();
  }

  Future<void> _load() async {
    final api = widget.controller.api;
    if (api == null) {
      if (widget.controller.demo) {
        rawTun.text = '# Demo tunnels.conf\n';
        setState(() => loaded = true);
      }
      if (widget.focusRawTunnels) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _focusRaw());
      }
      return;
    }
    rawConf.text = await api.rawConfig();
    rawTun.text = await api.rawTunnels();
    setState(() => loaded = true);
    if (widget.focusRawTunnels) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _focusRaw());
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.controller.status;
    return PageFrame(
      title: 'Router',
      subtitle: 'NetDB stats, data directories, and raw i2pd configuration.',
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
            key: rawTunKey,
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
