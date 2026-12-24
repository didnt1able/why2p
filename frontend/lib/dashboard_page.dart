import 'package:material_ui/material_ui.dart';

import 'app_controller.dart';
import 'app_nav.dart';
import 'contrast.dart';
import 'models.dart';
import 'widgets.dart';

String shortRouterVersion(String raw) {
  final line = raw.split('\n').first.trim();
  return line.isEmpty ? 'i2pd' : line;
}

String routerHeadline(AppController controller) {
  final s = controller.status;
  final running = s.process.state == 'running';
  if (running) return s.router.ready ? 'Router ready' : 'Router starting';
  return 'Router ${s.process.state}';
}

class DashboardPage extends StatelessWidget {
  const DashboardPage({super.key, required this.controller});
  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final s = controller.status;
    final running = s.process.state == 'running';
    final reach = controller.reachabilityLabel.isEmpty
        ? s.router.netStatusText
        : controller.reachabilityLabel;
    final version = shortRouterVersion(
      s.process.version.isEmpty ? s.router.version : s.process.version,
    );
    return PageFrame(
      title: 'Dashboard',
      subtitle: 'Router status, live traffic and quick access to everything running on this node.',
      actions: [
        StatusPill(
          key: const Key('dashboard-reachability-pill'),
          label: reach.isEmpty ? 'Reachable' : reach,
          ok: running && s.router.ready,
        ),
        if (!controller.webMode)
          FilledButton.icon(
            onPressed: () => controller.run(
              (api) => api.launchBrowser(
                browserId: controller.selectedBrowserId,
                ephemeral: controller.ephemeralBrowser,
              ),
            ),
            icon: const Icon(Icons.open_in_browser),
            label: const Text('Launch I2P Browser'),
          ),
      ],
      child: ListView(
        key: const Key('dashboard-list'),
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
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  StatusOrb(state: s.process.state, ready: s.router.ready),
                  const SizedBox(width: 20),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          routerHeadline(controller),
                          style: Theme.of(context).textTheme.headlineSmall,
                        ),
                        const SizedBox(height: 6),
                        Text('$reach  ·  $version'),
                        if (controller.reachabilityExplanation.isNotEmpty) ...[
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
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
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
                            Chip(
                              label: Text(
                                'Uptime ${formatUptime(s.router.uptimeMs)}',
                              ),
                            ),
                            Chip(
                              label: Text('Preset ${_presetLabel(controller)}'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Flexible(
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      alignment: WrapAlignment.end,
                      children: [
                        FilledButton(
                          onPressed: running
                              ? null
                              : () => controller.run((api) => api.start()),
                          child: const Text('Start'),
                        ),
                        OutlinedButton.icon(
                          onPressed: running
                              ? () => controller.run((api) => api.stop())
                              : null,
                          icon: const Icon(Icons.power_settings_new, size: 18),
                          label: const Text('Stop'),
                        ),
                        OutlinedButton.icon(
                          onPressed: () =>
                              controller.run((api) => api.restart()),
                          icon: const Icon(Icons.refresh, size: 18),
                          label: const Text('Restart'),
                        ),
                        TextButton(
                          onPressed: () =>
                              controller.run((api) => api.graceful()),
                          child: const Text('Graceful shutdown'),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          LayoutBuilder(
            builder: (context, constraints) {
              final wide = constraints.maxWidth >= 760;
              final tiles = [
                MetricTile(
                  label: 'Uptime',
                  value: formatUptime(s.router.uptimeMs),
                  icon: Icons.timer_outlined,
                ),
                MetricTile(
                  label: 'Known peers',
                  value: formatCount(s.router.knownPeers),
                  icon: Icons.public,
                ),
                MetricTile(
                  label: 'Transit tunnels',
                  value: '${s.router.participatingTunnels}',
                  icon: Icons.alt_route,
                ),
                MetricTile(
                  label: 'Tunnel success',
                  value: '${s.router.tunnelSuccessRate}%',
                  icon: Icons.verified_outlined,
                ),
              ];
              if (!wide) {
                return GridView.count(
                  crossAxisCount: 2,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  mainAxisSpacing: 12,
                  crossAxisSpacing: 12,
                  childAspectRatio: 1.8,
                  children: tiles,
                );
              }
              return Row(
                children: [
                  for (var i = 0; i < tiles.length; i++) ...[
                    if (i > 0) const SizedBox(width: 12),
                    Expanded(child: tiles[i]),
                  ],
                ],
              );
            },
          ),
          const SizedBox(height: 16),
          LayoutBuilder(
            builder: (context, constraints) {
              final stacked = constraints.maxWidth < 980;
              final chart = Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 12,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            'Live bandwidth',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          Text(
                            'In ${formatRate(s.router.inboundBps)}',
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.primary,
                            ),
                          ),
                          Text(
                            'Out ${formatRate(s.router.outboundBps)}',
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.tertiary,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      BandwidthChart(samples: s.history),
                    ],
                  ),
                ),
              );
              final pools = _TunnelPoolsCard(controller: controller);
              if (stacked) {
                return Column(
                  children: [chart, const SizedBox(height: 12), pools],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(flex: 3, child: chart),
                  const SizedBox(width: 12),
                  Expanded(flex: 2, child: pools),
                ],
              );
            },
          ),
          const SizedBox(height: 16),
          LayoutBuilder(
            builder: (context, constraints) {
              final cards = [
                _ProxiesCard(controller: controller),
                _EepsitesCard(controller: controller),
                _TorrentsCard(controller: controller),
              ];
              if (constraints.maxWidth >= 980) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (var i = 0; i < cards.length; i++) ...[
                      if (i > 0) const SizedBox(width: 12),
                      Expanded(child: cards[i]),
                    ],
                  ],
                );
              }
              if (constraints.maxWidth >= 640) {
                return Column(
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: cards[0]),
                        const SizedBox(width: 12),
                        Expanded(child: cards[1]),
                      ],
                    ),
                    const SizedBox(height: 12),
                    cards[2],
                  ],
                );
              }
              return Column(
                children: [
                  for (var i = 0; i < cards.length; i++) ...[
                    if (i > 0) const SizedBox(height: 12),
                    cards[i],
                  ],
                ],
              );
            },
          ),
          const SizedBox(height: 16),
          TunnelVisualizer(
            tunnels: controller.liveTunnels,
            history: controller.status.history,
            inboundBps: controller.status.router.inboundBps,
            outboundBps: controller.status.router.outboundBps,
            successRate: controller.status.router.tunnelSuccessRate,
          ),
        ],
      ),
    );
  }

  String _presetLabel(AppController controller) {
    final current = controller.status.config;
    for (final preset in controller.perfPresets) {
      final share = int.tryParse('${preset['share']}') ?? -1;
      if ('${preset['bandwidth']}' == current.bandwidth &&
          share == current.share &&
          preset['notransit'] == current.notransit &&
          preset['floodfill'] == current.floodfill) {
        return '${preset['name']}';
      }
    }
    return 'Custom';
  }
}

class _TunnelPoolsCard extends StatelessWidget {
  const _TunnelPoolsCard({required this.controller});
  final AppController controller;

  @override
  Widget build(BuildContext context) {
    var established = 0;
    var building = 0;
    var expiring = 0;
    for (final tunnel in controller.liveTunnels) {
      switch (tunnel.state.toLowerCase()) {
        case 'building':
        case 'build':
          building++;
        case 'expiring':
        case 'failed':
          expiring++;
        default:
          established++;
      }
    }
    LiveTunnel? top;
    for (final tunnel in controller.liveTunnels) {
      top ??= tunnel;
    }
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Tunnel pools',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: _poolTile(
                    context,
                    key: const Key('pool-tile-established'),
                    value: '$established',
                    label: 'Established',
                    color: ContrastPalette.establishedFill(context),
                    foreground: ContrastPalette.establishedForeground(context),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _poolTile(
                    context,
                    key: const Key('pool-tile-building'),
                    value: '$building',
                    label: 'Building',
                    color: ContrastPalette.buildingFill(context),
                    foreground: ContrastPalette.buildingForeground(context),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _poolTile(
                    context,
                    key: const Key('pool-tile-expiring'),
                    value: '$expiring',
                    label: 'Expiring',
                    color: Theme.of(context)
                        .colorScheme
                        .surfaceContainerHighest,
                    foreground: Theme.of(context).colorScheme.onSurface,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            LinearProgressIndicator(
              value: controller.liveTunnels.isEmpty
                  ? 0
                  : established / controller.liveTunnels.length,
              minHeight: 8,
              borderRadius: BorderRadius.circular(99),
            ),
            const SizedBox(height: 12),
            Text(
              top == null
                  ? 'No live tunnels yet'
                  : 'Top tunnel  ${top.direction}  ${top.id}  ${top.bytes}',
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerRight,
              child: OutlinedButton(
                onPressed: () => AppNav.go(context, 'metrics'),
                child: const Text('Open Metrics →'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _poolTile(
    BuildContext context, {
    required Key key,
    required String value,
    required String label,
    required Color color,
    required Color foreground,
  }) {
    return Container(
      key: key,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            value,
            style: Theme.of(context).textTheme.headlineSmall
                ?.copyWith(color: foreground),
          ),
          Text(
            label,
            style: Theme.of(context).textTheme.labelMedium
                ?.copyWith(color: foreground),
          ),
        ],
      ),
    );
  }
}

class _ProxiesCard extends StatelessWidget {
  const _ProxiesCard({required this.controller});
  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final s = controller.status;
    final rows = [
      (
        'HTTP',
        s.proxies['http'] ?? '127.0.0.1:4444',
        s.config.httpproxy.enabled,
      ),
      (
        'SOCKS5',
        s.proxies['socks'] ?? '127.0.0.1:4447',
        s.config.socksproxy.enabled,
      ),
      ('SAM v3', s.proxies['sam'] ?? '127.0.0.1:7656', s.config.sam.enabled),
    ];
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Local proxies',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            for (final row in rows)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    Icon(
                      Icons.circle,
                      key: Key('proxy-dot-${row.$1}'),
                      size: 10,
                      color: row.$3
                          ? ContrastPalette.okDot(context)
                          : ContrastPalette.idleDot(context),
                    ),
                    const SizedBox(width: 8),
                    SizedBox(width: 64, child: Text(row.$1)),
                    Expanded(
                      child: Text(
                        row.$2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontFamily: 'monospace'),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Copy ${row.$1}',
                      onPressed: () => copyWithFeedback(context, row.$2),
                      icon: const Icon(Icons.copy, size: 18),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Chip(
                  label: Text(
                    controller.ephemeralBrowser
                        ? 'Ephemeral on'
                        : 'Ephemeral off',
                  ),
                ),
                TextButton(
                  onPressed: () => AppNav.go(context, 'settings'),
                  child: const Text('Browser profile setting'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _EepsitesCard extends StatelessWidget {
  const _EepsitesCard({required this.controller});
  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final sites = controller.eepsites.take(4).toList();
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  'Hosted eepsites',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(width: 8),
                Chip(label: Text('${controller.eepsites.length}')),
              ],
            ),
            const SizedBox(height: 8),
            if (sites.isEmpty) const Text('No eepsites yet.'),
            for (final site in sites)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.language),
                title: Text(site.name, overflow: TextOverflow.ellipsis),
                subtitle: Text(
                  site.b32.isEmpty ? site.localUrl : site.b32,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: Chip(
                  label: Text(site.running ? 'Running' : 'Stopped'),
                ),
              ),
            Align(
              alignment: Alignment.centerRight,
              child: OutlinedButton(
                onPressed: () => AppNav.go(context, 'eepsites'),
                child: const Text('Manage eepsites →'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TorrentsCard extends StatelessWidget {
  const _TorrentsCard({required this.controller});
  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final items = controller.torrents.take(4).toList();
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  'Active torrents',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(width: 8),
                Chip(label: Text('${controller.activeTorrentCount}')),
              ],
            ),
            const SizedBox(height: 8),
            if (items.isEmpty) const Text('No torrents yet.'),
            for (final item in items)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            controller.torrentName(item),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        Chip(label: Text('${item['state'] ?? ''}')),
                      ],
                    ),
                    const SizedBox(height: 4),
                    LinearProgressIndicator(
                      value: ((item['progress'] as num?) ?? 0) / 100,
                      minHeight: 6,
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ],
                ),
              ),
            Align(
              alignment: Alignment.centerRight,
              child: OutlinedButton(
                onPressed: () => AppNav.go(context, 'torrents'),
                child: const Text('Open Torrents →'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
