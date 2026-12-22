import 'package:material_ui/material_ui.dart';

import 'app_controller.dart';
import 'models.dart';
import 'widgets.dart';

class TorrentsPage extends StatefulWidget {
  const TorrentsPage({super.key, required this.controller});
  final AppController controller;

  @override
  State<TorrentsPage> createState() => _TorrentsPageState();
}

class _TorrentsPageState extends State<TorrentsPage>
    with SingleTickerProviderStateMixin {
  late final TabController tabs;
  final magnet = TextEditingController();
  final torrentPath = TextEditingController();
  final createPath = TextEditingController();
  final folder = TextEditingController();

  @override
  void initState() {
    super.initState();
    tabs = TabController(length: 2, vsync: this);
    folder.text = widget.controller.torrentDownloadDir;
  }

  @override
  void dispose() {
    tabs.dispose();
    magnet.dispose();
    torrentPath.dispose();
    createPath.dispose();
    folder.dispose();
    super.dispose();
  }

  Future<void> _note(Future<String> action) async {
    final message = await action;
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.clearSnackBars();
    messenger.showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    return PageFrame(
      title: 'Torrents',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TabBar(
            controller: tabs,
            tabs: const [
              Tab(
                key: Key('torrents-tab-builtin'),
                text: 'Built-in I2P Torrents',
              ),
              Tab(key: Key('torrents-tab-external'), text: 'External Clients'),
            ],
          ),
          const SizedBox(height: 12),
          Expanded(
            child: TabBarView(
              controller: tabs,
              children: [_builtin(c), _external(c)],
            ),
          ),
        ],
      ),
    );
  }

  Widget _builtin(AppController c) {
    return ListView(
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Chip(
              key: const Key('sam-badge'),
              avatar: Icon(
                Icons.circle,
                size: 12,
                color: c.samReady ? Colors.green : Colors.orange,
              ),
              label: Text(
                c.samReady
                    ? 'SAMv3 ready ${c.samAddress}'
                    : 'SAMv3 ${c.samEnabled ? 'starting' : 'off'}',
              ),
            ),
            if (!c.samReady)
              TextButton(
                key: const Key('sam-enable'),
                onPressed: () => c.enableSam(),
                child: const Text('Enable SAMv3'),
              ),
            Text('HTTP proxy ${c.httpProxyAddress}'),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          'Peers and trackers stay on .i2p. Clearnet addresses are rejected.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Add a torrent',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: folder,
                        decoration: const InputDecoration(
                          labelText: 'Download folder',
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton(
                      onPressed: () => c.setTorrentDownloadDir(folder.text),
                      child: const Text('Use folder'),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: torrentPath,
                        decoration: const InputDecoration(
                          labelText: '.torrent path',
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      onPressed: () =>
                          _note(c.addTorrentFile(torrentPath.text)),
                      child: const Text('Add .torrent'),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton(
                      onPressed: () =>
                          _note(c.createI2PTorrent(createPath.text)),
                      child: const Text('Create .torrent'),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: createPath,
                  decoration: const InputDecoration(
                    labelText: 'File or folder to share',
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: magnet,
                        decoration: const InputDecoration(
                          labelText: 'I2P magnet',
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton(
                      onPressed: () => _note(c.addTorrentMagnet(magnet.text)),
                      child: const Text('Add Magnet'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 22),
        Row(
          children: [
            Text('Downloads', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(width: 10),
            Chip(
              visualDensity: VisualDensity.compact,
              label: Text('${c.torrents.length}'),
            ),
          ],
        ),
        const SizedBox(height: 14),
        if (c.torrents.isEmpty)
          const Text('No I2P torrents yet.')
        else
          for (var i = 0; i < c.torrents.length; i++) ...[
            if (i > 0) const SizedBox(height: 20),
            _card(c, c.torrents[i]),
          ],
        const SizedBox(height: 8),
      ],
    );
  }

  Widget _card(AppController c, Map<String, dynamic> item) {
    final id = '${item['id']}';
    final state = '${item['state'] ?? ''}';
    final progress = (item['progress'] as num?)?.toDouble() ?? 0;
    final down = (item['downSpeed'] as num?)?.toDouble() ?? 0;
    final up = (item['upSpeed'] as num?)?.toDouble() ?? 0;
    final size = (item['size'] as num?)?.toDouble() ?? 0;
    final peers = item['peers'] ?? 0;
    final ratio = (item['ratio'] as num?)?.toDouble() ?? 0;
    final error = '${item['error'] ?? ''}';
    final scheme = Theme.of(context).colorScheme;
    final chip = _stateChip(scheme, state);
    final expanded = c.torrentExpanded(id);
    return Card(
      key: Key('torrent-card-$id'),
      child: Padding(
        padding: expanded
            ? const EdgeInsets.fromLTRB(20, 18, 20, 18)
            : const EdgeInsets.fromLTRB(12, 10, 14, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            InkWell(
              key: Key('torrent-toggle-$id'),
              onTap: () => c.setTorrentExpanded(id, !expanded),
              borderRadius: BorderRadius.circular(12),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(
                  children: [
                    Icon(
                      expanded ? Icons.expand_less : Icons.expand_more,
                      color: scheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        '${item['name'] ?? id}',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                    if (!expanded) ...[
                      const SizedBox(width: 12),
                      Text(
                        '${progress.toStringAsFixed(0)}%',
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                    ],
                    const SizedBox(width: 12),
                    Chip(
                      visualDensity: VisualDensity.compact,
                      label: Text(state.isEmpty ? 'idle' : state),
                      labelStyle: Theme.of(context).textTheme.labelMedium
                          ?.copyWith(color: chip.$2),
                      side: BorderSide.none,
                      backgroundColor: chip.$1,
                    ),
                  ],
                ),
              ),
            ),
            SizedBox(height: expanded ? 14 : 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(99),
              child: LinearProgressIndicator(
                value: (progress / 100).clamp(0, 1),
                minHeight: expanded ? 8 : 6,
              ),
            ),
            if (expanded) ...[
              const SizedBox(height: 14),
              Wrap(
                spacing: 18,
                runSpacing: 10,
                children: [
                  _metric('Progress', '${progress.toStringAsFixed(0)}%'),
                  _metric('Size', _formatSize(size)),
                  _metric('Peers', '$peers'),
                  _metric('Down', formatRate(down)),
                  _metric('Up', formatRate(up)),
                  _metric('Ratio', ratio.toStringAsFixed(2)),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                'Tracker ${item['tracker'] ?? ''}',
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: scheme.onSurfaceVariant),
              ),
              if (error.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  error,
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(color: scheme.error),
                ),
              ],
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (state == 'paused')
                    OutlinedButton(
                      onPressed: () => c.setTorrentState(id, 'downloading'),
                      child: const Text('Resume'),
                    )
                  else
                    OutlinedButton(
                      onPressed: () => c.setTorrentState(id, 'paused'),
                      child: const Text('Pause'),
                    ),
                  OutlinedButton(
                    onPressed: () => c.removeTorrent(id),
                    child: const Text('Remove'),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  (Color, Color) _stateChip(ColorScheme scheme, String state) {
    switch (state) {
      case 'downloading':
      case 'checking':
        return (scheme.primaryContainer, scheme.onPrimaryContainer);
      case 'seeding':
        return (scheme.tertiaryContainer, scheme.onTertiaryContainer);
      case 'paused':
        return (scheme.surfaceContainerHighest, scheme.onSurfaceVariant);
      default:
        return (scheme.surfaceContainerHighest, scheme.onSurface);
    }
  }

  Widget _metric(String label, String value) {
    final scheme = Theme.of(context).colorScheme;
    return ConstrainedBox(
      constraints: const BoxConstraints(minWidth: 72),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: Theme.of(context).textTheme.labelSmall
                ?.copyWith(color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 2),
          Text(value, style: Theme.of(context).textTheme.bodyMedium),
        ],
      ),
    );
  }

  String _formatSize(double bytes) {
    if (bytes <= 0) return 'Size pending';
    if (bytes >= 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    if (bytes >= 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
    return '${bytes.toStringAsFixed(0)} B';
  }

  Widget _external(AppController c) {
    const summary =
        'Session\\I2P\\Enabled=true\n'
        'Session\\I2P\\Address=127.0.0.1\n'
        'Session\\I2P\\Port=7656\n'
        'Session\\I2P\\MixedMode=false\n'
        'Session\\AnonymousModeEnabled=true\n'
        'Session\\DHTEnabled=false\n'
        'Session\\PeXEnabled=false\n'
        'Session\\LSDEnabled=false';
    return ListView(
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('SAMv3 127.0.0.1:7656'),
                Text('HTTP proxy ${c.httpProxyAddress}'),
                if (!c.samReady)
                  TextButton(
                    onPressed: () => c.enableSam(),
                    child: const Text('Enable SAMv3'),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        for (final client in c.torrentClients) ...[
          _clientCard(c, client, summary),
          const SizedBox(height: 16),
        ],
        if (c.torrentClients.isEmpty) ...[
          _clientCard(c, {
            'id': 'qbittorrent',
            'name': 'qBittorrent',
            'installed': false,
            'summary': 'Apply I2P-only settings, then restart qBittorrent.',
          }, summary),
          const SizedBox(height: 16),
          _clientCard(c, {
            'id': 'biglybt',
            'name': 'BiglyBT',
            'installed': false,
            'summary': 'Point the I2P plugin at SAMv3 and the HTTP proxy.',
          }, summary),
        ],
      ],
    );
  }

  Widget _clientCard(
    AppController c,
    Map<String, dynamic> client,
    String summary,
  ) {
    final id = '${client['id']}';
    final installed = client['installed'] == true;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${client['name']}',
              style: Theme.of(context).textTheme.titleSmall,
            ),
            Text(installed ? 'Installed' : 'Not installed'),
            Text('${client['summary'] ?? ''}'),
            const SizedBox(height: 8),
            if (id == 'qbittorrent') ...[
              SelectableText(summary),
              const SizedBox(height: 8),
              FilledButton(
                onPressed: () => _note(c.applyQBittorrent()),
                child: const Text('Apply I2P-Only Config'),
              ),
            ] else ...[
              const SelectableText(
                '1. Open BiglyBT and install the I2P plugin.\n'
                '2. Set the SAMv3 router to 127.0.0.1:7656.\n'
                '3. Set the HTTP proxy to 127.0.0.1:4444.\n'
                '4. Disable mixed mode, DHT, PEX, and LSD.',
              ),
            ],
            if (installed)
              OutlinedButton(
                onPressed: () => c.launchTorrentClient(id),
                child: const Text('Launch'),
              ),
          ],
        ),
      ),
    );
  }
}
