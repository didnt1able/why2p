import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'app_controller.dart';
import 'models.dart';
import 'torrent_drop_card.dart';
import 'widgets.dart';

class EepsitesPage extends StatefulWidget {
  const EepsitesPage({super.key, required this.controller});
  final AppController controller;

  @override
  State<EepsitesPage> createState() => _EepsitesPageState();
}

class _EepsitesPageState extends State<EepsitesPage> {
  final search = TextEditingController();
  String filter = 'all';
  String sort = 'activity';
  String? selectedId;
  int inspectorTab = 0;
  Map<String, dynamic> live = {};
  Timer? _poll;
  bool logPaused = false;
  String logFilter = 'all';
  final logQuery = TextEditingController();
  final custom404 = TextEditingController();
  final rateLimit = TextEditingController();
  final vanityHost = TextEditingController();
  final inboundLength = TextEditingController();
  final inboundQuantity = TextEditingController();
  final outboundLength = TextEditingController();
  final outboundQuantity = TextEditingController();
  String? _settingsBoundId;
  bool _settingsDirty = false;
  bool _syncingSettings = false;

  AppController get c => widget.controller;

  @override
  void initState() {
    super.initState();
    search.addListener(() => setState(() {}));
    for (final controller in _settingsControllers) {
      controller.addListener(_markSettingsDirty);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _ensureSelection();
      _refreshLive();
    });
    _poll = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!logPaused) _refreshLive();
    });
  }

  @override
  void dispose() {
    _poll?.cancel();
    search.dispose();
    logQuery.dispose();
    for (final controller in _settingsControllers) {
      controller.dispose();
    }
    super.dispose();
  }

  List<TextEditingController> get _settingsControllers => [
    custom404,
    rateLimit,
    vanityHost,
    inboundLength,
    inboundQuantity,
    outboundLength,
    outboundQuantity,
  ];

  void _markSettingsDirty() {
    if (_syncingSettings) return;
    _settingsDirty = true;
  }

  void _setControllerText(TextEditingController controller, String value) {
    if (controller.text == value) return;
    controller.value = TextEditingValue(
      text: value,
      selection: TextSelection.collapsed(offset: value.length),
    );
  }

  void _syncSettingsFromSite(Eepsite site, {bool force = false}) {
    if (!force && _settingsBoundId == site.id && _settingsDirty) {
      return;
    }
    if (!force && _settingsBoundId == site.id) {
      return;
    }
    _syncingSettings = true;
    _setControllerText(custom404, site.custom404);
    _setControllerText(rateLimit, '${site.rateLimit}');
    _setControllerText(vanityHost, site.vanityHost);
    _setControllerText(inboundLength, site.inboundLength);
    _setControllerText(inboundQuantity, site.inboundQuantity);
    _setControllerText(outboundLength, site.outboundLength);
    _setControllerText(outboundQuantity, site.outboundQuantity);
    _settingsBoundId = site.id;
    _settingsDirty = false;
    _syncingSettings = false;
  }

  List<Eepsite> get _visible {
    final q = search.text.trim().toLowerCase();
    final sites = [
      for (final site in c.eepsites)
        if (_matchesFilter(site) && _matchesQuery(site, q)) site,
    ];
    sites.sort((a, b) {
      switch (sort) {
        case 'name':
          return a.name.toLowerCase().compareTo(b.name.toLowerCase());
        case 'status':
          return (b.running ? 1 : 0).compareTo(a.running ? 1 : 0);
        default:
          return b.requestsPerMin.compareTo(a.requestsPerMin);
      }
    });
    return sites;
  }

  bool _matchesFilter(Eepsite site) {
    switch (filter) {
      case 'running':
        return site.running;
      case 'static':
        return site.mode == 'static';
      case 'proxy':
        return site.mode == 'proxy';
      default:
        return true;
    }
  }

  bool _matchesQuery(Eepsite site, String q) {
    if (q.isEmpty) return true;
    return [
      site.name,
      site.b32,
      site.vanityHost,
      site.slug,
      site.mode,
    ].join(' ').toLowerCase().contains(q);
  }

  Eepsite? get _selected {
    final id = selectedId;
    if (id == null) return null;
    for (final site in c.eepsites) {
      if (site.id == id) return site;
    }
    return null;
  }

  void _ensureSelection() {
    if (!mounted) return;
    final visible = _visible;
    if (selectedId != null && c.eepsites.any((s) => s.id == selectedId)) {
      return;
    }
    setState(() {
      selectedId = visible.isNotEmpty
          ? visible.first.id
          : (c.eepsites.isEmpty ? null : c.eepsites.first.id);
    });
    final selected = _selected;
    if (selected != null) {
      _syncSettingsFromSite(selected, force: true);
    }
  }

  Future<void> _refreshLive() async {
    final id = selectedId ?? '';
    try {
      live = await c.eepsiteLive(id: id);
      final totals = Map<String, dynamic>.from(live['totals'] as Map? ?? {});
      for (final raw in (live['sites'] as List? ?? const [])) {
        if (raw is! Map) continue;
        final row = Map<String, dynamic>.from(raw);
        for (final site in c.eepsites) {
          if (site.id == '${row['id']}') {
            site.requestsPerMin = (row['requestsPerMin'] is num)
                ? (row['requestsPerMin'] as num).toDouble()
                : site.requestsPerMin;
            site.sparkline = [
              for (final n in (row['sparkline'] as List? ?? site.sparkline))
                n is int ? n : int.tryParse('$n') ?? 0,
            ];
            if ('${row['health'] ?? ''}'.isNotEmpty) {
              site.health = '${row['health']}';
            }
          }
        }
      }
      live['totals'] = totals;
    } catch (_) {}
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final selected = _selected;
    return PageFrame(
      title: 'Eepsites',
      subtitle: 'Host local sites on I2P and manage destination keys.',
      actions: [
        FilledButton.icon(
          key: const Key('create-eepsite'),
          onPressed: () => _createSite(context),
          icon: const Icon(Icons.add),
          label: const Text('New Eepsite'),
        ),
        OutlinedButton.icon(
          key: const Key('open-keys'),
          onPressed: () => _openKeys(context),
          icon: const Icon(Icons.vpn_key_outlined),
          label: const Text('Keys'),
        ),
      ],
      child: Column(
        children: [
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final stacked = constraints.maxWidth < 720;
                final master = _masterPane();
                final detail = selected == null
                    ? const Center(child: Text('Select an eepsite to inspect.'))
                    : _inspector(selected);
                if (stacked) {
                  final masterHeight = (constraints.maxHeight * 0.40).clamp(
                    200.0,
                    260.0,
                  );
                  return Column(
                    children: [
                      SizedBox(height: masterHeight, child: master),
                      const SizedBox(height: 12),
                      Expanded(child: detail),
                    ],
                  );
                }
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(width: 320, child: master),
                    const SizedBox(width: 16),
                    Expanded(child: detail),
                  ],
                );
              },
            ),
          ),
          const SizedBox(height: 10),
          _statusStrip(),
        ],
      ),
    );
  }

  Widget _masterPane() {
    final sites = _visible;
    final running = c.eepsites.where((s) => s.running).length;
    final staticCount = c.eepsites.where((s) => s.mode == 'static').length;
    final proxyCount = c.eepsites.where((s) => s.mode == 'proxy').length;
    return LayoutBuilder(
      builder: (context, constraints) {
        final tight = constraints.maxHeight < 230;
        return Column(
          children: [
            TextField(
              key: const Key('eepsite-search'),
              controller: search,
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'Search eepsites or .b32.i2p',
                isDense: true,
              ),
            ),
            if (!tight) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  _filterChip('all', 'All ${c.eepsites.length}'),
                  _filterChip('running', 'Running $running'),
                  _filterChip('static', 'Static $staticCount'),
                  _filterChip('proxy', 'Proxy $proxyCount'),
                ],
              ),
            ],
            const SizedBox(height: 10),
            Expanded(
              child: sites.isEmpty
                  ? const Center(child: Text('No eepsites match this filter.'))
                  : ListView.separated(
                      itemCount: sites.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (context, i) => _siteCard(sites[i]),
                    ),
            ),
            if (!tight) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  OutlinedButton.icon(
                    key: const Key('destination-keys'),
                    onPressed: () => _openKeys(context),
                    icon: const Icon(Icons.vpn_key_outlined, size: 18),
                    label: Text('Keys  ${c.keys.length}'),
                  ),
                  DropdownButton<String>(
                    key: const Key('eepsite-sort'),
                    value: sort,
                    items: const [
                      DropdownMenuItem(
                        value: 'activity',
                        child: Text('Sort: Activity'),
                      ),
                      DropdownMenuItem(
                        value: 'name',
                        child: Text('Sort: Name'),
                      ),
                      DropdownMenuItem(
                        value: 'status',
                        child: Text('Sort: Status'),
                      ),
                    ],
                    onChanged: (v) => setState(() => sort = v ?? 'activity'),
                  ),
                ],
              ),
            ],
          ],
        );
      },
    );
  }

  Widget _filterChip(String id, String label) {
    return FilterChip(
      key: Key('filter-$id'),
      label: Text(label),
      selected: filter == id,
      onSelected: (_) => setState(() => filter = id),
    );
  }

  Widget _siteCard(Eepsite site) {
    final selected = site.id == selectedId;
    final scheme = Theme.of(context).colorScheme;
    final health = site.health.isEmpty
        ? (site.running ? 'built' : 'stopped')
        : site.health;
    final dot = switch (health) {
      'built' => const Color(0xFF3DDC97),
      'degraded' => const Color(0xFFE0B15A),
      _ => scheme.outline,
    };
    return Material(
      color: selected
          ? scheme.primary.withValues(alpha: 0.10)
          : scheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        key: Key('site-row-${site.id}'),
        borderRadius: BorderRadius.circular(14),
        onTap: () {
          setState(() => selectedId = site.id);
          _syncSettingsFromSite(site, force: true);
          _refreshLive();
        },
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: dot,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      site.name,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                  ),
                  _modeBadge(site.mode),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                site.b32,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '${site.running ? 'Running' : 'Stopped'}  ·  ${site.requestsPerMin.toStringAsFixed(1)} req/min  ·  ${site.vanityHost.isEmpty ? 'no .i2p name' : site.vanityHost}',
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                  SizedBox(
                    width: 72,
                    height: 22,
                    child: CustomPaint(
                      painter: _SparkPainter(site.sparkline, scheme.primary),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _modeBadge(String mode) {
    final proxy = mode == 'proxy';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: proxy
            ? const Color(0xFF3A2A55)
            : Theme.of(context).colorScheme.secondaryContainer,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        proxy ? 'Proxy' : 'Static',
        style: Theme.of(context).textTheme.labelSmall,
      ),
    );
  }

  Widget _inspector(Eepsite site) {
    final stats = Map<String, dynamic>.from(live['stats'] as Map? ?? {});
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final compact = constraints.maxHeight < 420;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _inspectorHeader(site, compact: compact),
                if (!compact) ...[
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      if (site.b32.isNotEmpty)
                        CopyChip(
                          key: const Key('copy-eepsite-b32'),
                          label: 'b32',
                          value: site.b32.length > 22
                              ? '${site.b32.substring(0, 22)}…'
                              : site.b32,
                          copyValue: site.b32,
                        ),
                      if (site.localPort > 0)
                        CopyChip(
                          label: 'Local',
                          value: '127.0.0.1:${site.localPort}',
                        ),
                    ],
                  ),
                ],
                const SizedBox(height: 8),
                if (compact)
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        _tabChip(0, 'Overview', 'inspector-tab-overview'),
                        _tabChip(1, 'Files', 'inspector-tab-files'),
                        _tabChip(2, 'Logs', 'inspector-tab-logs'),
                        _tabChip(3, 'Domain', 'inspector-tab-domain'),
                        _tabChip(4, 'Settings', 'inspector-tab-settings'),
                      ],
                    ),
                  )
                else
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      _tabChip(0, 'Overview', 'inspector-tab-overview'),
                      _tabChip(1, 'Files & Deploy', 'inspector-tab-files'),
                      _tabChip(2, 'Access Logs', 'inspector-tab-logs'),
                      _tabChip(3, 'Domain & Keys', 'inspector-tab-domain'),
                      _tabChip(4, 'Settings', 'inspector-tab-settings'),
                    ],
                  ),
                const Divider(height: 18),
                Expanded(child: _tabBody(site, stats)),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _tabChip(int index, String label, String keyName) {
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: ChoiceChip(
        key: Key(keyName),
        label: Text(label),
        selected: inspectorTab == index,
        onSelected: (_) => setState(() => inspectorTab = index),
      ),
    );
  }

  Widget _inspectorHeader(Eepsite site, {bool compact = false}) {
    if (compact) {
      return Row(
        children: [
          Expanded(
            child: Text(
              site.name,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
          OutlinedButton(
            key: Key('toggle-${site.id}'),
            onPressed: () => c.setEepsiteRunning(site.id, !site.running),
            child: Text(site.running ? 'Stop' : 'Start'),
          ),
          IconButton(
            tooltip: 'Restart',
            onPressed: () => c.rebuildEepsite(site.id),
            icon: const Icon(Icons.refresh),
          ),
          IconButton(
            key: Key('delete-site-${site.id}'),
            tooltip: 'Delete',
            onPressed: () => _confirmDeleteSite(site),
            icon: const Icon(Icons.delete_outline),
          ),
        ],
      );
    }
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(site.name, style: Theme.of(context).textTheme.titleLarge),
        Chip(label: Text(site.running ? 'Running' : 'Stopped')),
        _modeBadge(site.mode),
        if (site.vanityHost.isNotEmpty)
          Chip(label: Text('${site.vanityHost} · registered')),
        OutlinedButton.icon(
          onPressed: site.b32.isEmpty
              ? null
              : () => c.run(
                  (api) => api.launchBrowser(
                    browserId: c.selectedBrowserId,
                    url: 'http://${site.b32}/',
                  ),
                ),
          icon: const Icon(Icons.open_in_browser, size: 18),
          label: const Text('Open'),
        ),
        OutlinedButton(
          key: Key('toggle-${site.id}'),
          onPressed: () => c.setEepsiteRunning(site.id, !site.running),
          child: Text(site.running ? 'Stop' : 'Start'),
        ),
        IconButton(
          tooltip: 'Restart',
          onPressed: () => c.rebuildEepsite(site.id),
          icon: const Icon(Icons.refresh),
        ),
        IconButton(
          key: Key('delete-site-${site.id}'),
          tooltip: 'Delete',
          onPressed: () => _confirmDeleteSite(site),
          icon: const Icon(Icons.delete_outline),
        ),
        PopupMenuButton<String>(
          key: Key('site-more-${site.id}'),
          onSelected: (value) async {
            if (value == 'folder') {
              await c.run((api) => api.openEepsiteFolder(site.id));
            } else if (value == 'delete') {
              await _confirmDeleteSite(site);
            }
          },
          itemBuilder: (_) => [
            const PopupMenuItem(value: 'folder', child: Text('Open folder')),
            const PopupMenuItem(value: 'delete', child: Text('Delete')),
          ],
        ),
      ],
    );
  }

  Widget _tabBody(Eepsite site, Map<String, dynamic> stats) {
    switch (inspectorTab) {
      case 1:
        return site.mode == 'static'
            ? _FilesDeployTab(controller: c, site: site)
            : const Center(
                child: Text(
                  'Proxy sites forward to a local port and have no files.',
                ),
              );
      case 2:
        return _logsTab(stats, full: true);
      case 3:
        return _domainTab(site);
      case 4:
        return _settingsTab(site);
      default:
        return _overviewTab(site, stats);
    }
  }

  Widget _overviewTab(Eepsite site, Map<String, dynamic> stats) {
    final health = Map<String, dynamic>.from(live['health'] as Map? ?? {});
    final chart = (stats['chart6h'] as List? ?? const [])
        .whereType<Map>()
        .map((e) => (e['requests'] is num) ? (e['requests'] as num).toInt() : 0)
        .toList();
    return ListView(
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            final traffic = Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Traffic  requests per 5 min · last 6 h',
                  style: Theme.of(context).textTheme.labelLarge,
                ),
                const SizedBox(height: 8),
                SizedBox(
                  height: 92,
                  width: double.infinity,
                  child: CustomPaint(
                    painter: _BarPainter(
                      chart.isEmpty ? site.sparkline : chart,
                      Theme.of(context).colorScheme.primary,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 16,
                  runSpacing: 8,
                  children: [
                    _kpi(
                      'Requests · 24h',
                      '${stats['requests24h'] ?? stats['hits'] ?? 0}',
                    ),
                    _kpi(
                      'Requests / min',
                      '${stats['requestsPerMin'] ?? site.requestsPerMin}',
                    ),
                    _kpi(
                      'Served · 24h',
                      _bytes(stats['bytes24h'] ?? stats['bytes'] ?? 0),
                    ),
                    _kpi(
                      'Errors',
                      '${stats['errorRate'] is num ? (((stats['errorRate'] as num) * 100).toStringAsFixed(1)) : '0'}%',
                    ),
                  ],
                ),
              ],
            );
            final healthCard = _healthCard(site, health);
            if (constraints.maxWidth < 720) {
              return Column(
                children: [traffic, const SizedBox(height: 12), healthCard],
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(flex: 3, child: traffic),
                const SizedBox(width: 12),
                Expanded(flex: 2, child: healthCard),
              ],
            );
          },
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            StatusPill(
              label: site.directoryListing
                  ? 'Directory listing on'
                  : 'Directory listing off',
              ok: site.directoryListing,
            ),
            StatusPill(
              label: site.custom404.isEmpty
                  ? 'Custom 404 off'
                  : 'Custom 404 · ${site.custom404}',
              ok: site.custom404.isNotEmpty,
            ),
            StatusPill(
              label: site.readOnly ? 'Read-only (GET/HEAD)' : 'Writes allowed',
              ok: site.readOnly,
            ),
            StatusPill(
              label: site.rateLimit <= 0
                  ? 'Rate limit off'
                  : 'Rate limit · ${site.rateLimit}/min',
              ok: site.rateLimit > 0,
            ),
          ],
        ),
        const SizedBox(height: 12),
        SizedBox(height: 220, child: _logsTab(stats, full: false)),
      ],
    );
  }

  Widget _kpi(String label, String value) {
    return SizedBox(
      width: 120,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: Theme.of(context).textTheme.bodySmall),
          Text(value, style: Theme.of(context).textTheme.titleMedium),
        ],
      ),
    );
  }

  Widget _healthCard(Eepsite site, Map<String, dynamic> health) {
    final status = '${health['status'] ?? site.health}';
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Tunnel health  ${health['name'] ?? 'eepsite-${site.slug}'}',
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                ),
                Chip(label: Text(status.isEmpty ? 'unknown' : status)),
              ],
            ),
            const SizedBox(height: 8),
            _hopDots(
              'INBOUND',
              _asInt(health['inboundLength'], 3),
              _asInt(health['inboundQuantity'], 5),
            ),
            _hopDots(
              'OUTBOUND',
              _asInt(health['outboundLength'], 3),
              _asInt(health['outboundQuantity'], 5),
            ),
            const SizedBox(height: 6),
            Text('LeaseSet  ${health['leaseSet'] ?? 'unknown'}'),
            Text(
              'Local server  ${health['localServer'] ?? '127.0.0.1:${site.localPort}'}',
            ),
            Text(
              'Signature  ${health['signatureType'] ?? 'EdDSA-SHA512-Ed25519 (7)'}',
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                OutlinedButton(
                  onPressed: () => setState(() => inspectorTab = 4),
                  child: const Text('Change hops...'),
                ),
                FilledButton.tonal(
                  key: const Key('rebuild-tunnels'),
                  onPressed: () => c.rebuildEepsite(site.id),
                  child: const Text('Rebuild tunnels'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _hopDots(String label, int length, int quantity) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('$label · $length hops × $quantity'),
          for (var q = 0; q < quantity.clamp(1, 6); q++)
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Row(
                children: [
                  for (var h = 0; h < length.clamp(1, 6); h++)
                    Container(
                      width: 8,
                      height: 8,
                      margin: const EdgeInsets.only(right: 10),
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.primary,
                        shape: BoxShape.circle,
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _logsTab(Map<String, dynamic> stats, {required bool full}) {
    final recent = (stats['recent'] as List? ?? const [])
        .whereType<Map>()
        .toList();
    final q = logQuery.text.trim().toLowerCase();
    final rows = [
      for (final raw in recent.reversed)
        if ((logFilter != 'errors' || _asInt(raw['status'], 0) >= 400) &&
            (q.isEmpty || '${raw['path']}'.toLowerCase().contains(q)))
          raw,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                full
                    ? 'Access log'
                    : 'Access log  last 40 kept in memory · streaming',
                style: Theme.of(context).textTheme.labelLarge,
              ),
            ),
            ChoiceChip(
              label: const Text('All'),
              selected: logFilter == 'all',
              onSelected: (_) => setState(() => logFilter = 'all'),
            ),
            const SizedBox(width: 6),
            ChoiceChip(
              label: const Text('Errors'),
              selected: logFilter == 'errors',
              onSelected: (_) => setState(() => logFilter = 'errors'),
            ),
            if (full) ...[
              const SizedBox(width: 8),
              TextButton(
                onPressed: () => setState(() => logPaused = !logPaused),
                child: Text(logPaused ? 'Resume' : 'Pause'),
              ),
              TextButton(
                onPressed: selectedId == null
                    ? null
                    : () => c.clearEepsiteLogs(selectedId!),
                child: const Text('Clear'),
              ),
            ],
          ],
        ),
        if (full) ...[
          const SizedBox(height: 8),
          TextField(
            controller: logQuery,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              hintText: 'Search path',
              isDense: true,
            ),
          ),
        ],
        const SizedBox(height: 8),
        Expanded(
          child: rows.isEmpty
              ? const Text('No requests recorded yet.')
              : ListView.builder(
                  itemCount: rows.length,
                  itemBuilder: (context, i) {
                    final row = rows[i];
                    final time = '${row['time'] ?? ''}';
                    final clock = time.length >= 19
                        ? time.substring(11, 19)
                        : time;
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 64,
                            child: Text(clock, overflow: TextOverflow.ellipsis),
                          ),
                          SizedBox(
                            width: 44,
                            child: Text('${row['method'] ?? ''}'),
                          ),
                          Expanded(
                            child: Text(
                              '${row['path'] ?? ''}',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          SizedBox(
                            width: 36,
                            child: Text('${row['status'] ?? ''}'),
                          ),
                          SizedBox(
                            width: 58,
                            child: Text(
                              _bytes(row['bytes'] ?? 0),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          SizedBox(
                            width: 52,
                            child: Text(
                              '${row['durationMs'] ?? 0} ms',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _domainTab(Eepsite site) {
    final vanity = Map<String, dynamic>.from(live['vanity'] as Map? ?? {});
    return ListView(
      children: [
        Text('Destination', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        if (site.b32.isNotEmpty)
          CopyChip(
            key: const Key('copy-eepsite-domain-b32'),
            label: 'b32',
            value: site.b32,
          ),
        const SizedBox(height: 8),
        SelectableText(site.destination),
        const SizedBox(height: 16),
        Text(
          'Vanity .i2p name',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        Text(
          site.vanityHost.isEmpty
              ? 'No vanity hostname saved yet.'
              : site.vanityHost,
        ),
        const SizedBox(height: 8),
        StatusPill(
          label: vanity['match'] == true
              ? 'Resolves to this destination'
              : '${vanity['detail'] ?? 'Not verified'}',
          ok: vanity['match'] == true,
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          children: [
            FilledButton(
              onPressed: () => _domainHelper(site),
              child: const Text('Register .i2p'),
            ),
            OutlinedButton(
              onPressed: () => c.run(
                (api) => api.launchBrowser(
                  browserId: c.selectedBrowserId,
                  url: 'http://reg.i2p/',
                ),
              ),
              child: const Text('Open reg.i2p'),
            ),
            OutlinedButton(
              onPressed: () => c.run(
                (api) => api.launchBrowser(
                  browserId: c.selectedBrowserId,
                  url: 'http://stats.i2p/',
                ),
              ),
              child: const Text('Open stats.i2p'),
            ),
            OutlinedButton(
              onPressed: () async {
                final result = await c.checkEepsiteVanity(
                  site.id,
                  host: site.vanityHost,
                );
                live['vanity'] = result;
                if (mounted) setState(() {});
              },
              child: const Text('Verify resolution'),
            ),
          ],
        ),
        const SizedBox(height: 20),
        Text('Destination key', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        Text(site.keys),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          children: [
            OutlinedButton(
              onPressed: () => _backupKey(site.keys),
              child: const Text('Export / backup .dat'),
            ),
            OutlinedButton(
              onPressed: () => _importKey(context),
              child: const Text('Import .dat'),
            ),
          ],
        ),
      ],
    );
  }

  Widget _settingsTab(Eepsite site) {
    _syncSettingsFromSite(site);
    return ListView(
      children: [
        SwitchListTile(
          key: const Key('setting-directory-listing'),
          title: const Text('Directory listing'),
          value: site.directoryListing,
          onChanged: (v) =>
              c.updateEepsiteSettings({'id': site.id, 'directoryListing': v}),
        ),
        SwitchListTile(
          key: const Key('setting-read-only'),
          title: const Text('Read-only (GET/HEAD only)'),
          value: site.readOnly,
          onChanged: (v) =>
              c.updateEepsiteSettings({'id': site.id, 'readOnly': v}),
        ),
        SwitchListTile(
          key: const Key('setting-security-headers'),
          title: const Text('Security headers'),
          subtitle: const Text(
            'X-Content-Type-Options, Referrer-Policy, X-Frame-Options',
          ),
          value: site.securityHeaders,
          onChanged: (v) =>
              c.updateEepsiteSettings({'id': site.id, 'securityHeaders': v}),
        ),
        if (site.mode == 'proxy')
          SwitchListTile(
            key: const Key('rewrite-origin-edit'),
            title: const Text('Rewrite Origin for local apps'),
            value: site.rewriteOrigin,
            onChanged: (v) => c.setEepsiteRewriteOrigin(site.id, v),
          ),
        const SizedBox(height: 8),
        TextField(
          key: const Key('setting-custom-404'),
          controller: custom404,
          decoration: const InputDecoration(labelText: 'Custom 404 page path'),
        ),
        const SizedBox(height: 8),
        TextField(
          key: const Key('setting-rate-limit'),
          controller: rateLimit,
          decoration: const InputDecoration(
            labelText: 'Rate limit (requests/min)',
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          key: const Key('setting-vanity-host'),
          controller: vanityHost,
          decoration: const InputDecoration(labelText: 'Vanity .i2p hostname'),
        ),
        const SizedBox(height: 12),
        Text('Tunnel hops', style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            SizedBox(
              width: 140,
              child: TextField(
                key: const Key('setting-inbound-length'),
                controller: inboundLength,
                decoration: const InputDecoration(labelText: 'Inbound length'),
              ),
            ),
            SizedBox(
              width: 140,
              child: TextField(
                key: const Key('setting-inbound-quantity'),
                controller: inboundQuantity,
                decoration: const InputDecoration(
                  labelText: 'Inbound quantity',
                ),
              ),
            ),
            SizedBox(
              width: 140,
              child: TextField(
                key: const Key('setting-outbound-length'),
                controller: outboundLength,
                decoration: const InputDecoration(labelText: 'Outbound length'),
              ),
            ),
            SizedBox(
              width: 140,
              child: TextField(
                key: const Key('setting-outbound-quantity'),
                controller: outboundQuantity,
                decoration: const InputDecoration(
                  labelText: 'Outbound quantity',
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton(
            key: const Key('save-eepsite-settings'),
            onPressed: () async {
              final siteId = site.id;
              final submitted404 = custom404.text.trim();
              final submittedRate = rateLimit.text.trim();
              final submittedVanity = vanityHost.text.trim();
              final submittedInLen = inboundLength.text.trim();
              final submittedOutLen = outboundLength.text.trim();
              final submittedInQty = inboundQuantity.text.trim();
              final submittedOutQty = outboundQuantity.text.trim();
              await c.updateEepsiteSettings({
                'id': siteId,
                'custom404': submitted404,
                'rateLimit': int.tryParse(submittedRate) ?? 0,
                'vanityHost': submittedVanity,
                'inboundLength': submittedInLen,
                'outboundLength': submittedOutLen,
                'inboundQuantity': submittedInQty,
                'outboundQuantity': submittedOutQty,
              });
              if (!mounted || selectedId != siteId) return;
              if (custom404.text.trim() != submitted404 ||
                  rateLimit.text.trim() != submittedRate ||
                  vanityHost.text.trim() != submittedVanity ||
                  inboundLength.text.trim() != submittedInLen ||
                  outboundLength.text.trim() != submittedOutLen ||
                  inboundQuantity.text.trim() != submittedInQty ||
                  outboundQuantity.text.trim() != submittedOutQty) {
                return;
              }
              _settingsDirty = false;
              final selected = _selected;
              if (selected != null && selected.id == siteId) {
                _syncSettingsFromSite(selected, force: true);
              }
            },
            child: const Text('Save settings'),
          ),
        ),
      ],
    );
  }

  Widget _statusStrip() {
    final totals = Map<String, dynamic>.from(live['totals'] as Map? ?? {});
    final running =
        totals['running'] ?? c.eepsites.where((s) => s.running).length;
    final stopped =
        totals['stopped'] ?? c.eepsites.where((s) => !s.running).length;
    final rpm =
        totals['requestsPerMin'] ??
        c.eepsites.fold<double>(0, (n, s) => n + s.requestsPerMin);
    final served = totals['servedPerSec'] ?? 0;
    final built =
        totals['builtTunnels'] ??
        c.eepsites.where((s) => s.health == 'built').length;
    final folder =
        '${live['sitesFolder'] ?? totals['sitesFolder'] ?? '~/.local/share/why2p/eepsites'}';
    return Container(
      key: const Key('eepsite-status-strip'),
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Wrap(
        spacing: 16,
        runSpacing: 6,
        children: [
          Text('Eepsites  $running running · $stopped stopped'),
          Text('Requests  ${_num(rpm)} / min'),
          Text('${_bytes(served)}/s served'),
          Text('HTTP server tunnels  $built built'),
          Text('Sites folder: $folder'),
        ],
      ),
    );
  }

  Future<void> _openKeys(BuildContext context) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SizedBox(
        height: 520,
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    'Destination keys',
                    style: Theme.of(ctx).textTheme.titleLarge,
                  ),
                  FilledButton.icon(
                    key: const Key('generate-key'),
                    onPressed: () => _generateKey(ctx),
                    icon: const Icon(Icons.vpn_key_outlined),
                    label: const Text('Generate Key File'),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                key: const Key('import-key'),
                onPressed: () => _importKey(ctx),
                icon: const Icon(Icons.file_open_outlined),
                label: const Text('Import .dat'),
              ),
              const SizedBox(height: 12),
              Expanded(
                child: ListView(
                  children: [
                    for (final key in c.keys)
                      ListTile(
                        title: Text(key.name),
                        subtitle: Text(key.b32),
                        trailing: Wrap(
                          children: [
                            IconButton(
                              tooltip: 'Backup',
                              onPressed: () => _backupKey(key.name),
                              icon: const Icon(Icons.save_alt),
                            ),
                            IconButton(
                              key: Key('delete-key-${key.name}'),
                              onPressed: () => _confirmDeleteKey(key),
                              icon: const Icon(Icons.delete_outline),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _createSite(BuildContext context) async {
    final name = TextEditingController();
    final root = TextEditingController();
    final proxyPort = TextEditingController();
    final mode = ValueNotifier('static');
    final template = ValueNotifier('minimal');
    final generate = ValueNotifier(true);
    final rewriteOrigin = ValueNotifier(true);
    final selectedKey = ValueNotifier(c.keys.isEmpty ? '' : c.keys.first.name);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Create Eepsite'),
        content: SizedBox(
          width: 460,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  key: const Key('eepsite-name'),
                  controller: name,
                  decoration: const InputDecoration(labelText: 'Name'),
                ),
                const SizedBox(height: 12),
                ValueListenableBuilder(
                  valueListenable: mode,
                  builder: (_, value, _) => Column(
                    children: [
                      DropdownButtonFormField<String>(
                        initialValue: value,
                        items: const [
                          DropdownMenuItem(
                            value: 'static',
                            child: Text('Static folder'),
                          ),
                          DropdownMenuItem(
                            value: 'proxy',
                            child: Text('Local port proxy'),
                          ),
                        ],
                        onChanged: (v) => mode.value = v ?? 'static',
                      ),
                      const SizedBox(height: 12),
                      if (value == 'static') ...[
                        DropdownButtonFormField<String>(
                          key: const Key('eepsite-template'),
                          initialValue: template.value,
                          decoration: const InputDecoration(
                            labelText: 'Starter template',
                          ),
                          items: const [
                            DropdownMenuItem(
                              value: 'minimal',
                              child: Text('Minimal Landing Page'),
                            ),
                            DropdownMenuItem(
                              value: 'blog',
                              child: Text('Personal Blog'),
                            ),
                            DropdownMenuItem(
                              value: 'files',
                              child: Text('File Drop / Downloads'),
                            ),
                            DropdownMenuItem(
                              value: 'docs',
                              child: Text('Docs / Wiki'),
                            ),
                          ],
                          onChanged: (v) => template.value = v ?? 'minimal',
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: root,
                          decoration: const InputDecoration(
                            labelText:
                                'Folder (optional, starter files if empty)',
                          ),
                        ),
                      ] else ...[
                        TextField(
                          controller: proxyPort,
                          decoration: const InputDecoration(
                            labelText: 'Local port on 127.0.0.1',
                          ),
                        ),
                        SwitchListTile(
                          key: const Key('rewrite-origin'),
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Rewrite Origin for local apps'),
                          value: rewriteOrigin.value,
                          onChanged: (v) => rewriteOrigin.value = v,
                        ),
                      ],
                    ],
                  ),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Generate a new .dat key file'),
                  value: generate.value,
                  onChanged: (v) => generate.value = v,
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const Key('confirm-create-eepsite'),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Create'),
          ),
        ],
      ),
    );
    if (ok == true && name.text.trim().isNotEmpty) {
      await c.createEepsite({
        'name': name.text.trim(),
        'mode': mode.value,
        'root': root.text.trim(),
        'proxyPort': int.tryParse(proxyPort.text.trim()) ?? 0,
        'generateKey': generate.value,
        'keys': generate.value ? '' : selectedKey.value,
        'template': template.value,
        'rewriteOrigin': rewriteOrigin.value,
        'start': true,
      });
      _ensureSelection();
    }
  }

  Future<void> _domainHelper(Eepsite site) async {
    final helper = await c.domainHelper(
      host: site.vanityHost.isEmpty ? site.slug : site.vanityHost,
      destination: site.destination,
      key: site.destination.isEmpty ? site.keys : '',
    );
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('.i2p domain registration'),
        content: SizedBox(
          width: 520,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('${helper['helper'] ?? ''}'),
              const SizedBox(height: 12),
              SelectableText(
                '${helper['payload'] ?? ''}',
                key: const Key('domain-payload'),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                children: [
                  FilledButton(
                    onPressed: () => copyWithFeedback(
                      context,
                      '${helper['payload'] ?? ''}',
                      message: 'Copied payload',
                    ),
                    child: const Text('Copy payload'),
                  ),
                  OutlinedButton(
                    onPressed: () => c.run(
                      (api) => api.launchBrowser(
                        browserId: c.selectedBrowserId,
                        url: '${helper['reg'] ?? 'http://reg.i2p/'}',
                      ),
                    ),
                    child: const Text('Open reg.i2p'),
                  ),
                ],
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Future<void> _generateKey(BuildContext context) async {
    final name = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Generate Key File'),
        content: TextField(
          key: const Key('key-name'),
          controller: name,
          decoration: const InputDecoration(labelText: 'Filename'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const Key('confirm-generate-key'),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Generate'),
          ),
        ],
      ),
    );
    if (ok == true && name.text.trim().isNotEmpty) {
      await c.generateKey(name.text.trim());
    }
  }

  Future<void> _importKey(BuildContext context) async {
    final path = TextEditingController();
    final name = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Import .dat key file'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: path,
              decoration: const InputDecoration(
                labelText: 'Existing .dat path',
              ),
            ),
            TextField(
              controller: name,
              decoration: const InputDecoration(
                labelText: 'Save as (optional)',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Import'),
          ),
        ],
      ),
    );
    if (ok == true && path.text.trim().isNotEmpty) {
      await c.run((api) async {
        await api.importKey(path.text.trim(), name: name.text.trim());
      });
    }
  }

  Future<void> _backupKey(String name) async {
    final path = TextEditingController(text: '/tmp/$name');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Backup destination key'),
        content: TextField(
          controller: path,
          decoration: const InputDecoration(labelText: 'Save .dat to path'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Export'),
          ),
        ],
      ),
    );
    if (ok == true && path.text.trim().isNotEmpty) {
      await c.backupKey(name, path.text.trim());
    }
  }

  Future<void> _confirmDeleteSite(Eepsite site) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete eepsite'),
        content: Text(
          'Delete ${site.name}? The local web server and HTTP tunnel will be removed.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const Key('confirm-delete-site'),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await c.deleteEepsite(site.id);
      _ensureSelection();
    }
  }

  Future<void> _confirmDeleteKey(DestKey key) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete key file'),
        content: Text(
          'Delete ${key.name}? This cannot be undone if no backup exists.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const Key('confirm-delete-key'),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok == true) await c.deleteKey(key.name);
  }
}

class _FilesDeployTab extends StatefulWidget {
  const _FilesDeployTab({required this.controller, required this.site});
  final AppController controller;
  final Eepsite site;

  @override
  State<_FilesDeployTab> createState() => _FilesDeployTabState();
}

class _FilesDeployTabState extends State<_FilesDeployTab> {
  final path = TextEditingController(text: 'index.html');
  final body = TextEditingController();
  List<Map<String, dynamic>> files = [];
  bool loading = true;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  @override
  void didUpdateWidget(covariant _FilesDeployTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.site.id != widget.site.id) _reload();
  }

  Future<void> _reload() async {
    setState(() => loading = true);
    final tree = await widget.controller.siteTree(widget.site.id);
    files = _flatten(tree);
    try {
      body.text = await widget.controller.readSiteFile(
        widget.site.id,
        path.text.trim().isEmpty ? 'index.html' : path.text.trim(),
      );
    } catch (_) {
      body.text = '';
    }
    if (mounted) setState(() => loading = false);
  }

  List<Map<String, dynamic>> _flatten(Map<String, dynamic> node) {
    final out = <Map<String, dynamic>>[];
    for (final kid in (node['children'] as List? ?? []).whereType<Map>()) {
      final map = Map<String, dynamic>.from(kid);
      out.add(map);
      if (map['dir'] == true) out.addAll(_flatten(map));
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    if (loading) return const Center(child: CircularProgressIndicator());
    return ListView(
      children: [
        TorrentDropCard(
          onDropped: (paths) async {
            await widget.controller.deployEepsitePaths(widget.site.id, [
              for (final p in paths) p.path,
            ]);
            await _reload();
          },
          builder: (hovering) => Container(
            width: double.infinity,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: hovering
                    ? Theme.of(context).colorScheme.primary
                    : Theme.of(context).dividerColor,
              ),
            ),
            child: const Text('Drop files or folders here to deploy'),
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 4,
          children: [
            TextButton(
              key: const Key('studio-new-file'),
              onPressed: () async {
                await widget.controller.writeSiteFile(
                  widget.site.id,
                  'untitled.html',
                  '',
                );
                await _reload();
              },
              child: const Text('New file'),
            ),
            TextButton(
              onPressed: () async {
                await widget.controller.studioAction({
                  'id': widget.site.id,
                  'action': 'mkdir',
                  'path': 'assets',
                });
                await _reload();
              },
              child: const Text('New folder'),
            ),
            for (final tmpl in ['minimal', 'blog', 'files', 'docs'])
              TextButton(
                onPressed: () async {
                  await widget.controller.studioAction({
                    'id': widget.site.id,
                    'action': 'write',
                    'path': 'index.html',
                    'to': '<h1>${widget.site.name}</h1>',
                  });
                  await _reload();
                },
                child: Text(tmpl),
              ),
            FilledButton(
              key: const Key('save-eepsite-file'),
              onPressed: () => widget.controller.writeSiteFile(
                widget.site.id,
                path.text.trim().isEmpty ? 'index.html' : path.text.trim(),
                body.text,
              ),
              child: const Text('Save'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: 140,
          child: ListView(
            key: const Key('studio-tree'),
            children: [
              for (final file in files)
                ListTile(
                  dense: true,
                  title: Text(
                    '${file['path']}',
                    overflow: TextOverflow.ellipsis,
                  ),
                  selected: path.text == '${file['path']}',
                  onTap: file['dir'] == true
                      ? null
                      : () async {
                          path.text = '${file['path']}';
                          body.text = await widget.controller.readSiteFile(
                            widget.site.id,
                            path.text,
                          );
                          setState(() {});
                        },
                ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          key: const Key('eepsite-editor'),
          controller: body,
          minLines: 8,
          maxLines: 12,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(labelText: 'Contents'),
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: 160,
          child: SingleChildScrollView(
            key: const Key('eepsite-preview'),
            child: SitePreview(path: path.text, source: body.text),
          ),
        ),
      ],
    );
  }
}

class SitePreview extends StatelessWidget {
  const SitePreview({super.key, required this.path, required this.source});
  final String path;
  final String source;

  @override
  Widget build(BuildContext context) {
    final stripped = source
        .replaceAll(RegExp(r'<style[\s\S]*?</style>', caseSensitive: false), '')
        .replaceAll(
          RegExp(r'<script[\s\S]*?</script>', caseSensitive: false),
          '',
        );
    final blocks = RegExp(
      r'<(h1|h2|h3|p|li|title)[^>]*>([\s\S]*?)</\1>',
      caseSensitive: false,
    ).allMatches(stripped);
    if (blocks.isEmpty) {
      return Text(stripped.replaceAll(RegExp(r'<[^>]+>'), ' ').trim());
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final m in blocks)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              m.group(2)!.replaceAll(RegExp(r'<[^>]+>'), '').trim(),
              style: m.group(1)!.toLowerCase() == 'h1'
                  ? Theme.of(context).textTheme.headlineSmall
                  : Theme.of(context).textTheme.bodyMedium,
            ),
          ),
      ],
    );
  }
}

class _SparkPainter extends CustomPainter {
  _SparkPainter(this.values, this.color);
  final List<int> values;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty) return;
    final maxV = values.fold<int>(1, (n, v) => v > n ? v : n);
    final path = Path();
    for (var i = 0; i < values.length; i++) {
      final x = values.length == 1 ? 0.0 : size.width * i / (values.length - 1);
      final y = size.height - (values[i] / maxV) * size.height;
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6,
    );
  }

  @override
  bool shouldRepaint(covariant _SparkPainter oldDelegate) =>
      oldDelegate.values != values;
}

class _BarPainter extends CustomPainter {
  _BarPainter(this.values, this.color);
  final List<int> values;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty) return;
    final maxV = values.fold<int>(1, (n, v) => v > n ? v : n);
    final w = size.width / values.length;
    final paint = Paint()..color = color.withValues(alpha: 0.85);
    for (var i = 0; i < values.length; i++) {
      final h = (values[i] / maxV) * size.height;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(i * w + 1, size.height - h, (w - 2).clamp(1, 12), h),
          const Radius.circular(2),
        ),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _BarPainter oldDelegate) =>
      oldDelegate.values != values;
}

int _asInt(dynamic v, int fallback) {
  if (v is int) return v;
  return int.tryParse('$v') ?? fallback;
}

String _bytes(dynamic v) {
  final n = v is num ? v.toDouble() : double.tryParse('$v') ?? 0;
  if (n >= 1024 * 1024) return '${(n / (1024 * 1024)).toStringAsFixed(1)} MB';
  if (n >= 1024) return '${(n / 1024).toStringAsFixed(1)} KB';
  return '${n.toStringAsFixed(0)} B';
}

String _num(dynamic v) {
  if (v is num) return v.toStringAsFixed(1);
  return '$v';
}
