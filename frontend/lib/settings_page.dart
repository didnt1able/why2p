import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import 'app_controller.dart';
import 'contrast.dart';
import 'models.dart';
import 'open_url.dart';
import 'theme.dart';
import 'widgets.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({
    super.key,
    required this.controller,
    this.focusServices = false,
  });
  final AppController controller;
  final bool focusServices;
  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _ServiceDraft {
  _ServiceDraft(ServiceConfig src)
    : enabled = src.enabled,
      address = TextEditingController(text: src.address),
      port = TextEditingController(text: '${src.port}');
  bool enabled;
  final TextEditingController address;
  final TextEditingController port;

  String get listen =>
      '${address.text.trim().isEmpty ? '127.0.0.1' : address.text.trim()}:${port.text.trim()}';

  void dispose() {
    address.dispose();
    port.dispose();
  }

  ServiceConfig toConfig() => ServiceConfig(
    enabled: enabled,
    address: address.text.trim().isEmpty ? '127.0.0.1' : address.text.trim(),
    port: int.tryParse(port.text.trim()) ?? 0,
  );
}

class _SettingsPageState extends State<SettingsPage> {
  final passphrase = TextEditingController();
  final backupPath = TextEditingController(text: 'i2pd-backup.enc');
  final httpOut = TextEditingController();
  final socksOut = TextEditingController();
  final servicesKey = GlobalKey();
  String? backupStatus;
  bool socksOutEnabled = false;
  bool _notesOpen = false;
  late Map<String, _ServiceDraft> drafts;
  String _savedFingerprint = '';

  static const _services = [
    ('httpproxy', 'HTTP proxy', 'Browser traffic to i2p sites', Icons.language),
    ('socksproxy', 'SOCKS5 proxy', 'Generic TCP apps and torrents', Icons.hub),
    ('sam', 'SAM v3', 'App API used by Torrents', Icons.alt_route),
    ('i2cp', 'I2CP', 'Legacy client protocol', Icons.device_hub),
    ('bob', 'BOB', 'Legacy bridge protocol', Icons.cable),
    (
      'i2pcontrol',
      'I2PControl',
      'JSON-RPC used by this app',
      Icons.settings_ethernet,
    ),
    ('webconsole', 'Web console', 'Built-in i2pd web console', Icons.web),
  ];

  @override
  void initState() {
    super.initState();
    _loadFromSaved();
    widget.controller.addListener(_onController);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (widget.controller.updateStatus.state == 'idle') {
        widget.controller.checkForUpdates();
      }
    });
    if (widget.focusServices) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToServices());
    }
  }

  @override
  void didUpdateWidget(covariant SettingsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.focusServices && !oldWidget.focusServices) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToServices());
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onController);
    passphrase.dispose();
    backupPath.dispose();
    httpOut.dispose();
    socksOut.dispose();
    for (final draft in drafts.values) {
      draft.dispose();
    }
    super.dispose();
  }

  void _scrollToServices() {
    final ctx = servicesKey.currentContext;
    if (ctx != null) {
      Scrollable.ensureVisible(
        ctx,
        duration: const Duration(milliseconds: 250),
      );
    }
  }

  ServiceConfig _svc(AppRouterConfig cfg, String id) {
    switch (id) {
      case 'httpproxy':
        return cfg.httpproxy;
      case 'socksproxy':
        return cfg.socksproxy;
      case 'sam':
        return cfg.sam;
      case 'i2cp':
        return cfg.i2cp;
      case 'bob':
        return cfg.bob;
      case 'i2pcontrol':
        return cfg.i2pcontrol;
      default:
        return cfg.webconsole;
    }
  }

  void _loadFromSaved() {
    final cfg = widget.controller.status.config;
    drafts = {
      for (final item in _services) item.$1: _ServiceDraft(_svc(cfg, item.$1)),
    };
    httpOut.text = cfg.httpOutproxy;
    socksOut.text = cfg.socksOutproxy;
    socksOutEnabled = cfg.socksOutproxyEnabled;
    _savedFingerprint = _fingerprintFromSaved();
  }

  String _fingerprintFromSaved() {
    final cfg = widget.controller.status.config;
    return [
      for (final item in _services)
        '${item.$1}:${_svc(cfg, item.$1).enabled}:${_svc(cfg, item.$1).address}:${_svc(cfg, item.$1).port}',
      cfg.httpOutproxy,
      cfg.socksOutproxy,
      '${cfg.socksOutproxyEnabled}',
    ].join('|');
  }

  String _fingerprintFromDraft() {
    return [
      for (final item in _services)
        '${item.$1}:${drafts[item.$1]!.enabled}:${drafts[item.$1]!.address.text.trim()}:${drafts[item.$1]!.port.text.trim()}',
      httpOut.text.trim(),
      socksOut.text.trim(),
      '$socksOutEnabled',
    ].join('|');
  }

  bool get _dirty => _fingerprintFromDraft() != _savedFingerprint;

  void _onController() {
    if (!mounted) return;
    if (!_dirty) {
      for (final draft in drafts.values) {
        draft.dispose();
      }
      setState(_loadFromSaved);
    } else {
      setState(() {});
    }
  }

  Future<void> _save() async {
    final cfg = AppRouterConfig.fromJson(
      widget.controller.status.config.toJson(),
    );
    cfg.httpproxy = drafts['httpproxy']!.toConfig();
    cfg.socksproxy = drafts['socksproxy']!.toConfig();
    cfg.sam = drafts['sam']!.toConfig();
    cfg.i2cp = drafts['i2cp']!.toConfig();
    cfg.bob = drafts['bob']!.toConfig();
    cfg.i2pcontrol = drafts['i2pcontrol']!.toConfig();
    cfg.webconsole = drafts['webconsole']!.toConfig();
    cfg.httpOutproxy = httpOut.text.trim();
    cfg.socksOutproxy = socksOut.text.trim();
    cfg.socksOutproxyEnabled = socksOutEnabled;
    final err = await widget.controller.saveRouterConfig(cfg);
    if (!mounted) return;
    if (err != null) {
      final messenger = ScaffoldMessenger.of(context);
      messenger.clearSnackBars();
      messenger.showSnackBar(
        SnackBar(content: Text('Could not save settings: $err')),
      );
      return;
    }
    for (final draft in drafts.values) {
      draft.dispose();
    }
    setState(_loadFromSaved);
  }

  void _discard() {
    for (final draft in drafts.values) {
      draft.dispose();
    }
    setState(_loadFromSaved);
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final s = c.settings;
    final version = c.status.process.version.isEmpty
        ? c.status.router.version
        : c.status.process.version;
    return PageFrame(
      title: 'Settings',
      subtitle: 'Services, proxies, appearance, app behaviour and backups.',
      actions: [
        StatusPill(
          label: version.trim().isEmpty ? 'i2pd' : version.split('\n').first,
        ),
      ],
      banner: _dirty
          ? UnsavedChangesBanner(
              message: 'Unsaved changes. Service changes restart the router.',
              onDiscard: _discard,
              onSave: _save,
            )
          : null,
      child: ListView(
        key: const Key('settings-list'),
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              final stacked = constraints.maxWidth < 820;
              final left = Column(
                children: [
                  _servicesCard(),
                  const SizedBox(height: 12),
                  _outproxyCard(),
                ],
              );
              final hideDesktop = kIsWeb || c.webMode;
              final right = Column(
                children: [
                  _updatesCard(c),
                  const SizedBox(height: 12),
                  _appearanceCard(c),
                  const SizedBox(height: 12),
                  _behaviourCard(c, s),
                  const SizedBox(height: 12),
                  _backupCard(c),
                  if (hideDesktop && c.authenticated) ...[
                    const SizedBox(height: 12),
                    _signOutCard(c),
                  ],
                ],
              );
              if (stacked) {
                return Column(
                  children: [left, const SizedBox(height: 12), right],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(flex: 3, child: left),
                  const SizedBox(width: 12),
                  Expanded(flex: 2, child: right),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _servicesCard() {
    final running = widget.controller.status.process.state == 'running';
    return Card(
      key: servicesKey,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Services & bridges',
              key: const Key('services-section'),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 4),
            Text(
              'Local listeners other apps connect to. Ports can be changed inline.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            const Row(
              children: [
                Expanded(flex: 3, child: Text('SERVICE')),
                Expanded(flex: 3, child: Text('LISTEN ADDRESS')),
                SizedBox(width: 118, child: Text('STATUS')),
                SizedBox(width: 72, child: Text('ENABLED')),
              ],
            ),
            const Divider(),
            for (final item in _services) _serviceRow(item, running),
          ],
        ),
      ),
    );
  }

  Widget _serviceRow((String, String, String, IconData) item, bool running) {
    final draft = drafts[item.$1]!;
    final listening = draft.enabled && running;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Expanded(
            flex: 3,
            child: Row(
              children: [
                Icon(item.$4, size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(item.$2),
                      Text(
                        item.$3,
                        style: Theme.of(context).textTheme.bodySmall,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            flex: 3,
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    key: Key('service-listen-${item.$1}'),
                    controller: draft.port,
                    decoration: InputDecoration(
                      isDense: true,
                      prefixText:
                          '${draft.address.text.trim().isEmpty ? '127.0.0.1' : draft.address.text.trim()}:',
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                IconButton(
                  tooltip: 'Copy ${item.$2}',
                  onPressed: () => copyWithFeedback(context, draft.listen),
                  icon: const Icon(Icons.copy, size: 18),
                ),
              ],
            ),
          ),
          SizedBox(
            width: 118,
            child: Align(
              alignment: Alignment.centerLeft,
              child: Container(
                key: Key('service-status-${item.$1}'),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: listening
                      ? ContrastPalette.listeningFill(context)
                      : Theme.of(context).colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  listening ? 'Listening' : 'Off',
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: listening
                        ? ContrastPalette.listeningForeground(context)
                        : Theme.of(context).colorScheme.onSurface,
                  ),
                ),
              ),
            ),
          ),
          SizedBox(
            width: 72,
            child: Switch(
              key: Key('service-enabled-${item.$1}'),
              value: draft.enabled,
              onChanged: (v) => setState(() => draft.enabled = v),
            ),
          ),
        ],
      ),
    );
  }

  Widget _outproxyCard() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  'Outproxies',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const Spacer(),
                const Chip(label: Text('Clearnet fallback')),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'Optional upstream proxy used when a request leaves I2P.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('http-outproxy'),
              controller: httpOut,
              decoration: const InputDecoration(labelText: 'HTTP outproxy'),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 8),
            TextField(
              key: const Key('socks-outproxy'),
              controller: socksOut,
              decoration: const InputDecoration(labelText: 'SOCKS outproxy'),
              onChanged: (_) => setState(() {}),
            ),
            SwitchListTile(
              key: const Key('socks-outproxy-enabled'),
              contentPadding: EdgeInsets.zero,
              title: const Text('Enable SOCKS outproxy'),
              subtitle: const Text(
                'Route unmatched SOCKS requests through the outproxy above',
              ),
              value: socksOutEnabled,
              onChanged: (v) => setState(() => socksOutEnabled = v),
            ),
          ],
        ),
      ),
    );
  }

  Widget _updatesCard(AppController c) {
    final u = c.updateStatus;
    final checking = u.state == 'checking';
    final downloading = u.state == 'downloading' || u.state == 'verifying';
    final webUi = kIsWeb || c.webMode;
    return Card(
      key: const Key('updates-card'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Updates',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                _updatePill(u),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              webUi
                  ? 'Check GitHub Releases for a newer container image.'
                  : 'Check GitHub Releases and replace this AppImage in place.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            Text(
              'Current version',
              style: Theme.of(context).textTheme.labelLarge,
            ),
            const SizedBox(height: 2),
            Text(
              u.currentVersion.trim().isEmpty ? 'dev' : u.currentVersion,
              key: const Key('updates-current-version'),
              style: Theme.of(context).textTheme.titleSmall,
            ),
            if (u.state == 'available' ||
                u.state == 'downloading' ||
                u.state == 'verifying' ||
                u.state == 'ready_to_restart') ...[
              const SizedBox(height: 12),
              Text(
                u.latestVersion.isEmpty
                    ? 'A newer release is available.'
                    : 'Latest release ${u.latestVersion}',
                key: const Key('updates-latest-version'),
              ),
              if (!webUi && u.assetSize > 0)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    '${u.assetName.isEmpty ? 'I2PD-Desktop-x86_64.AppImage' : u.assetName} · ${formatBytes(u.assetSize)}',
                    key: const Key('updates-asset-size'),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              if (u.releaseNotes.trim().isNotEmpty) ...[
                const SizedBox(height: 8),
                InkWell(
                  key: const Key('updates-notes-toggle'),
                  onTap: () => setState(() => _notesOpen = !_notesOpen),
                  child: Row(
                    children: [
                      Icon(
                        _notesOpen ? Icons.expand_less : Icons.expand_more,
                        size: 18,
                      ),
                      const SizedBox(width: 4),
                      const Text('Release notes'),
                    ],
                  ),
                ),
                if (_notesOpen)
                  Container(
                    key: const Key('updates-notes'),
                    margin: const EdgeInsets.only(top: 8),
                    constraints: const BoxConstraints(maxHeight: 140),
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: SingleChildScrollView(
                      child: Text(
                        u.releaseNotes.trim(),
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                  ),
              ],
            ],
            if (downloading) ...[
              const SizedBox(height: 12),
              LinearProgressIndicator(
                key: const Key('updates-progress'),
                value: u.progress,
              ),
              const SizedBox(height: 6),
              Text(
                _progressLabel(u),
                key: const Key('updates-progress-label'),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
            if (u.state == 'ready_to_restart') ...[
              const SizedBox(height: 12),
              Text(
                'The new AppImage is in place. Restart I2P Desktop to finish.',
                key: const Key('updates-restart-note'),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
            if (webUi) ...[
              const SizedBox(height: 8),
              Text(
                'This container cannot replace itself. Pull a new image and restart:\n'
                'podman compose pull && podman compose up -d\n'
                'docker compose pull && docker compose up -d\n'
                'Quadlet/systemd: podman auto-update',
                key: const Key('updates-container-note'),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ] else if (!u.canSelfUpdate &&
                (u.state == 'available' || u.updateAvailable)) ...[
              const SizedBox(height: 8),
              Text(
                'Self-update is available when I2P Desktop is running from a writable AppImage.',
                key: const Key('updates-appimage-note'),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
            if ((u.state == 'error' && u.error.trim().isNotEmpty) ||
                (c.error ?? '').contains('/v1/update/')) ...[
              const SizedBox(height: 8),
              Text(
                u.error.trim().isNotEmpty ? u.error : c.error!,
                key: const Key('updates-error'),
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.error,
                ),
              ),
            ],
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton(
                  key: const Key('updates-check'),
                  onPressed: checking || downloading
                      ? null
                      : () => c.checkForUpdates(),
                  child: Text(checking ? 'Checking…' : 'Check for updates'),
                ),
                if (u.state == 'available' && u.canSelfUpdate)
                  FilledButton(
                    key: const Key('updates-install'),
                    onPressed: () => c.installUpdate(),
                    child: const Text('Download & install'),
                  ),
                if (u.state == 'available' && !u.canSelfUpdate)
                  FilledButton(
                    key: const Key('updates-open-release'),
                    onPressed: u.releaseUrl.trim().isEmpty
                        ? null
                        : () => _openRelease(u.releaseUrl),
                    child: const Text('Open release page'),
                  ),
                if (u.state == 'ready_to_restart')
                  FilledButton(
                    key: const Key('updates-restart'),
                    onPressed: () => c.restartAfterUpdate(),
                    child: const Text('Restart to apply update'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _updatePill(UpdateStatus u) {
    final scheme = Theme.of(context).colorScheme;
    Color fill = scheme.surfaceContainerHighest;
    Color fg = scheme.onSurface;
    switch (u.state) {
      case 'up_to_date':
        fill = ContrastPalette.establishedFill(context);
        fg = ContrastPalette.establishedForeground(context);
      case 'available':
      case 'ready_to_restart':
        fill = ContrastPalette.buildingFill(context);
        fg = ContrastPalette.buildingForeground(context);
      case 'error':
        fill = ContrastPalette.warningFill(context);
        fg = ContrastPalette.warningForeground(context);
    }
    return Container(
      key: const Key('updates-status-pill'),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(99),
      ),
      child: Text(
        u.pillLabel,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(color: fg),
      ),
    );
  }

  String _progressLabel(UpdateStatus u) {
    if (u.state == 'verifying') return 'Verifying download…';
    final done = formatBytes(u.downloadedBytes);
    if (u.totalBytes > 0) {
      final pct = ((u.downloadedBytes / u.totalBytes) * 100).clamp(0, 100);
      return '$done / ${formatBytes(u.totalBytes)} · ${pct.toStringAsFixed(0)}%';
    }
    return done;
  }

  Future<void> _openRelease(String url) async {
    await openExternalUrl(url);
  }

  Widget _appearanceCard(AppController c) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Appearance', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 4),
            Text(
              'Follow the system or pick light or dark.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            SegmentedButton<ThemeMode>(
              segments: const [
                ButtonSegment(value: ThemeMode.system, label: Text('System')),
                ButtonSegment(value: ThemeMode.light, label: Text('Light')),
                ButtonSegment(value: ThemeMode.dark, label: Text('Dark')),
              ],
              selected: {c.themeMode},
              onSelectionChanged: (v) => c.setTheme(v.first),
            ),
            const SizedBox(height: 16),
            Text(
              'Torrents layout',
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const SizedBox(height: 4),
            Text(
              'Classic split, side inspector, or qBittorrent-style filter rail.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            Wrap(
              key: const Key('torrents-layout-setting'),
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final option in const [
                  ('classic', 'Classic split'),
                  ('side', 'Side inspector'),
                  ('rail', 'Filter rail'),
                ])
                  ChoiceChip(
                    key: Key('torrents-layout-${option.$1}'),
                    label: Text(option.$2),
                    selected: c.torrentsLayout == option.$1,
                    onSelected: (_) => c.setTorrentsLayout(option.$1),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            Text(
              'Accent colour',
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final entry in AppTheme.accents.entries)
                  InkWell(
                    key: Key('accent-${entry.key}'),
                    onTap: () => c.setAccent(entry.key),
                    borderRadius: BorderRadius.circular(99),
                    child: CircleAvatar(
                      radius: 16,
                      backgroundColor: entry.value,
                      child: c.accent == entry.key
                          ? Icon(
                              Icons.check,
                              key: Key('accent-check-${entry.key}'),
                              size: 16,
                              color: ContrastPalette.onSwatch(entry.value),
                            )
                          : null,
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _behaviourCard(AppController c, DesktopSettings s) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
              child: Text(
                'App behaviour',
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            if (!(kIsWeb || c.webMode))
              SwitchListTile(
                title: const Text('Minimize to tray'),
                subtitle: Text(
                  c.trayAvailable || c.demo
                      ? 'Keep i2pd running when the window is closed'
                      : 'Tray host not detected; closing the window still quits',
                ),
                value: s.minimizeToTray,
                onChanged: (v) async {
                  setState(() => s.minimizeToTray = v);
                  await c.persistSettings();
                },
              ),
            if (!(kIsWeb || c.webMode))
              SwitchListTile(
                title: const Text('Desktop notifications'),
                subtitle: const Text(
                  'Notify when the router is ready or an eepsite starts or stops',
                ),
                value: s.notifications,
                onChanged: (v) async {
                  setState(() => s.notifications = v);
                  await c.persistSettings();
                },
              ),
            if (!(kIsWeb || c.webMode))
              SwitchListTile(
                key: const Key('start-on-login'),
                title: const Text('Start on login'),
                subtitle: const Text(
                  'Writes ~/.config/autostart/i2pd-desktop.desktop',
                ),
                value: s.startOnLogin,
                onChanged: (v) async {
                  setState(() => s.startOnLogin = v);
                  await c.persistSettings();
                },
              ),
            if (!(kIsWeb || c.webMode))
              SwitchListTile(
                key: const Key('ephemeral-toggle'),
                title: const Text('Ephemeral browser sessions'),
                subtitle: const Text(
                  'Launch a fresh temporary profile and wipe it when the browser exits',
                ),
                value: c.ephemeralBrowser,
                onChanged: (v) => setState(() => c.setEphemeralBrowser(v)),
              ),
            if (kIsWeb || c.webMode)
              const ListTile(
                title: Text('Headless server'),
                subtitle: Text(
                  'This WebUI is running without a desktop tray, notifications, or local browser launch.',
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _signOutCard(AppController c) {
    return Card(
      key: const Key('web-sign-out-card'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            const Expanded(child: Text('Signed in to this WebUI session.')),
            OutlinedButton(
              key: const Key('web-sign-out'),
              onPressed: () => c.logout(),
              child: const Text('Sign out'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _backupCard(AppController c) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Backup & Restore',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 4),
            const Text(
              'Encrypted archive of keys, configs, addressbook and eepsites.',
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('backup-passphrase'),
              controller: passphrase,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'Passphrase'),
            ),
            const SizedBox(height: 8),
            TextField(
              key: const Key('backup-path'),
              controller: backupPath,
              decoration: const InputDecoration(labelText: 'Backup file'),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              children: [
                FilledButton(
                  key: const Key('backup-export'),
                  onPressed: () async {
                    if (passphrase.text.trim().isEmpty) {
                      setState(() => backupStatus = 'Passphrase is required');
                      return;
                    }
                    final api = c.api;
                    if (c.demo) {
                      setState(() => backupStatus = 'Demo backup ready');
                      return;
                    }
                    if (api == null) return;
                    try {
                      await api.exportBackup(
                        passphrase.text,
                        path: backupPath.text.trim(),
                      );
                      setState(() => backupStatus = 'Encrypted backup written');
                    } catch (e) {
                      setState(() => backupStatus = '$e');
                    }
                  },
                  child: const Text('Export backup'),
                ),
                OutlinedButton(
                  key: const Key('backup-restore'),
                  onPressed: () async {
                    if (passphrase.text.trim().isEmpty) {
                      setState(() => backupStatus = 'Passphrase is required');
                      return;
                    }
                    final api = c.api;
                    if (c.demo) {
                      setState(() => backupStatus = 'Demo restore complete');
                      return;
                    }
                    if (api == null) return;
                    try {
                      await api.restoreBackup(
                        passphrase.text,
                        path: backupPath.text.trim(),
                      );
                      setState(() => backupStatus = 'Backup restored');
                      await c.refreshAll();
                    } catch (e) {
                      setState(() => backupStatus = '$e');
                    }
                  },
                  child: const Text('Restore backup'),
                ),
              ],
            ),
            if (backupStatus != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(backupStatus!, key: const Key('backup-status')),
              ),
          ],
        ),
      ),
    );
  }
}
