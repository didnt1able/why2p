import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'app_controller.dart';
import 'contrast.dart';
import 'models.dart';
import 'torrent_drop.dart';
import 'torrent_drop_card.dart';
import 'torrent_sort.dart';
import 'widgets.dart';

class TorrentsPage extends StatefulWidget {
  const TorrentsPage({super.key, required this.controller});
  final AppController controller;

  @override
  State<TorrentsPage> createState() => _TorrentsPageState();
}

class _TorrentsPageState extends State<TorrentsPage> {
  final magnet = TextEditingController();
  final search = TextEditingController();
  TorrentSortField sort = TorrentSortField.added;
  bool reverseSort = false;

  @override
  void dispose() {
    magnet.dispose();
    search.dispose();
    super.dispose();
  }

  Future<void> _note(Future<String> action) async {
    String message;
    try {
      message = await action;
    } catch (error) {
      message = torrentActionError(error);
    }
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.clearSnackBars();
    messenger.showSnackBar(SnackBar(content: Text(message)));
  }

  Future<String?> _askPath({
    required String title,
    required String label,
    required String confirm,
    String initial = '',
  }) {
    return showDialog<String>(
      context: context,
      builder: (ctx) => _PathDialog(
        title: title,
        label: label,
        confirm: confirm,
        initial: initial,
      ),
    );
  }

  Future<void> _chooseTorrentFile(AppController c) async {
    final path = await _askPath(
      title: 'Open a .torrent file',
      label: '.torrent path',
      confirm: 'Add torrent',
    );
    if (path == null) return;
    await _note(c.addTorrentFile(path));
  }

  Future<void> _chooseSharePath(AppController c) async {
    final path = await _askPath(
      title: 'Share a file or folder',
      label: 'File or folder to share',
      confirm: 'Create torrent',
    );
    if (path == null) return;
    await _note(c.createI2PTorrent(path));
  }

  Future<void> _dropTorrentFiles(
    AppController c,
    List<DroppedPath> paths,
  ) async {
    final decision = decideTorrentFileDrop(paths);
    final messages = <String>[];
    for (final path in decision.accepted) {
      try {
        messages.add(await c.addTorrentFile(path));
      } catch (error) {
        messages.add(
          'Could not add ${DroppedPath(path).name}: ${torrentActionError(error)}',
        );
      }
    }
    if (decision.message != null) messages.add(decision.message!);
    if (messages.isEmpty) return;
    await _note(Future.value(messages.join(' ')));
  }

  Future<void> _dropSharePaths(AppController c, List<DroppedPath> paths) async {
    final decision = decideShareDrop(paths);
    if (!decision.hasAccepted) {
      if (decision.message != null) {
        await _note(Future.value(decision.message!));
      }
      return;
    }
    final messages = <String>[];
    for (final path in decision.accepted) {
      try {
        messages.add(await c.createI2PTorrent(path));
      } catch (error) {
        messages.add(
          'Could not share ${DroppedPath(path).name}: ${torrentActionError(error)}',
        );
      }
    }
    await _note(Future.value(messages.join(' ')));
  }

  Future<void> _copyTorrentField(String label, String value) async {
    if (value.trim().isEmpty) {
      await _note(Future.value('$label is not available'));
      return;
    }
    await Clipboard.setData(ClipboardData(text: value));
    await _note(Future.value('Copied $label'));
  }

  String _torrentExportName(AppController c, Map<String, dynamic> item) {
    var name = c.torrentName(item).trim();
    if (name.isEmpty) name = '${item['id'] ?? 'torrent'}';
    name = name.replaceAll('/', '_');
    if (!name.toLowerCase().endsWith('.torrent')) name = '$name.torrent';
    return name;
  }

  Future<void> _exportTorrent(
    AppController c,
    Map<String, dynamic> item,
  ) async {
    if (!c.torrentMetainfoAvailable(item)) {
      await _note(Future.value('Torrent metadata is not available yet'));
      return;
    }
    final fileName = _torrentExportName(c, item);
    var path = await c.pickTorrentExportPath(fileName);
    if (path == null) {
      if (!mounted) return;
      final folder = c.torrentDownloadDir.trim();
      path = await _askPath(
        title: 'Export .torrent',
        label: 'Save as',
        confirm: 'Export',
        initial: folder.isEmpty ? fileName : '$folder/$fileName',
      );
    }
    if (path == null || path.trim().isEmpty) return;
    await _note(c.exportTorrentFile('${item['id']}', path));
  }

  Future<void> _changeFolder(AppController c) async {
    final path = await _askPath(
      title: 'Download folder',
      label: 'Download folder',
      confirm: 'Use folder',
      initial: c.torrentDownloadDir,
    );
    if (path == null) return;
    await c.setTorrentDownloadDir(path);
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final scheme = Theme.of(context).colorScheme;
    return PageFrame(
      title: 'Torrents',
      subtitle: 'I2P-only torrents over SAMv3, with local download controls.',
      actions: [
        Chip(
          key: const Key('sam-badge'),
          avatar: Icon(
            Icons.circle,
            size: 12,
            color: c.samReady
                ? ContrastPalette.okDot(context)
                : ContrastPalette.warnDot(context),
          ),
          label: Text(
            c.samReady
                ? 'SAM ready · peers stay on .i2p'
                : 'SAMv3 ${c.samEnabled ? 'starting' : 'off'}',
          ),
        ),
        if (!c.samReady)
          TextButton(
            key: const Key('sam-enable'),
            onPressed: () => c.enableSam(),
            child: const Text('Enable SAMv3'),
          ),
      ],
      child: ListView(
        key: const Key('torrents-list'),
        padding: const EdgeInsets.only(top: 12),
        children: [
          _toolbar(c),
          const SizedBox(height: 14),
          _addPanel(c),
          const SizedBox(height: 22),
          _downloadsHeader(c),
          const SizedBox(height: 12),
          ..._torrentList(c, scheme),
          const SizedBox(height: 8),
        ],
      ),
    );
  }

  Widget _toolbar(AppController c) {
    final scheme = Theme.of(context).colorScheme;
    final folder = c.torrentDownloadDir.isEmpty
        ? 'Download folder not set'
        : c.torrentDownloadDir;
    return Wrap(
      spacing: 12,
      runSpacing: 10,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        SizedBox(
          width: 320,
          child: TextField(
            key: const Key('torrent-search'),
            controller: search,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              hintText: 'Search torrents',
              prefixIcon: Icon(Icons.search),
              isDense: true,
            ),
          ),
        ),
        SizedBox(
          width: 196,
          child: DropdownButtonFormField<TorrentSortField>(
            key: const Key('torrent-sort'),
            initialValue: sort,
            isDense: true,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'Sort by',
              isDense: true,
            ),
            items: [
              for (final field in torrentSortChoices)
                DropdownMenuItem(
                  key: Key('torrent-sort-${torrentSortKey(field)}'),
                  value: field,
                  child: Text(torrentSortLabel(field)),
                ),
            ],
            onChanged: (value) {
              if (value == null) return;
              setState(() {
                sort = value;
                reverseSort = false;
              });
            },
          ),
        ),
        IconButton.outlined(
          key: const Key('torrent-sort-reverse'),
          tooltip: reverseSort
              ? 'Reverse sort (${torrentSortDirectionHint(sort, true)})'
              : 'Reverse sort (${torrentSortDirectionHint(sort, false)})',
          onPressed: () => setState(() => reverseSort = !reverseSort),
          icon: Icon(reverseSort ? Icons.arrow_upward : Icons.arrow_downward),
        ),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.folder_outlined,
              size: 18,
              color: scheme.onSurfaceVariant,
            ),
            const SizedBox(width: 6),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 360),
              child: Text(
                'Saving to $folder',
                key: const Key('torrent-folder-label'),
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodyMedium
                    ?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ),
            TextButton(
              key: const Key('torrent-folder-change'),
              onPressed: () => _changeFolder(c),
              child: const Text('Change'),
            ),
          ],
        ),
      ],
    );
  }

  Widget _addPanel(AppController c) {
    return Card(
      key: const Key('torrent-add-panel'),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  'Add a torrent',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                Text(
                  'Choose one of these ways to add it',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            LayoutBuilder(
              builder: (context, constraints) {
                final wide = constraints.maxWidth >= 860;
                final cards = [
                  TorrentDropCard(
                    key: const Key('torrent-drop-open'),
                    onDropped: (paths) => _dropTorrentFiles(c, paths),
                    onError: (error) => _note(
                      Future.value(
                        'Could not add torrent: ${torrentActionError(error)}',
                      ),
                    ),
                    builder: (hovering) => _choiceCard(
                      icon: Icons.description_outlined,
                      title: 'Open a .torrent file',
                      subtitle: hovering
                          ? 'Drop .torrent file here'
                          : 'From this computer',
                      subtitleKey: hovering
                          ? const Key('torrent-drop-open-hint')
                          : null,
                      highlightSubtitle: hovering,
                      action: OutlinedButton(
                        key: const Key('torrent-choose-file'),
                        onPressed: () => _chooseTorrentFile(c),
                        child: const Text('Choose file'),
                      ),
                    ),
                  ),
                  _magnetCard(c),
                  TorrentDropCard(
                    key: const Key('torrent-drop-share'),
                    onDropped: (paths) => _dropSharePaths(c, paths),
                    onError: (error) => _note(
                      Future.value(
                        'Could not share: ${torrentActionError(error)}',
                      ),
                    ),
                    builder: (hovering) => _choiceCard(
                      icon: Icons.upload_outlined,
                      title: 'Share a file or folder',
                      subtitle: hovering
                          ? 'Drop file or folder to share'
                          : 'Create a torrent for others on I2P',
                      subtitleKey: hovering
                          ? const Key('torrent-drop-share-hint')
                          : null,
                      highlightSubtitle: hovering,
                      action: OutlinedButton(
                        key: const Key('torrent-choose-share'),
                        onPressed: () => _chooseSharePath(c),
                        child: const Text('Choose…'),
                      ),
                    ),
                  ),
                ];
                if (!wide) {
                  return Column(
                    children: [
                      for (var i = 0; i < cards.length; i++) ...[
                        if (i > 0) const SizedBox(height: 10),
                        cards[i],
                      ],
                    ],
                  );
                }
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: cards[0]),
                    const SizedBox(width: 10),
                    Expanded(flex: 2, child: cards[1]),
                    const SizedBox(width: 10),
                    Expanded(child: cards[2]),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _choiceCard({
    required IconData icon,
    required String title,
    required String subtitle,
    required Widget action,
    Key? subtitleKey,
    bool highlightSubtitle = false,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, color: scheme.primary),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      Text(
                        subtitle,
                        key: subtitleKey,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: highlightSubtitle
                              ? scheme.primary
                              : scheme.onSurfaceVariant,
                          fontWeight: highlightSubtitle
                              ? FontWeight.w600
                              : FontWeight.normal,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Align(alignment: Alignment.centerLeft, child: action),
          ],
        ),
      ),
    );
  }

  Widget _magnetCard(AppController c) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.link, color: scheme.primary),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Paste an I2P magnet link',
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      Text(
                        'Starts with magnet:?',
                        style: Theme.of(context).textTheme.bodySmall
                            ?.copyWith(color: scheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const Key('torrent-magnet-field'),
                    controller: magnet,
                    decoration: const InputDecoration(
                      hintText: 'magnet:?xt=urn:btih:…',
                      isDense: true,
                    ),
                    onSubmitted: (_) => _note(c.addTorrentMagnet(magnet.text)),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  key: const Key('torrent-add-magnet'),
                  onPressed: () => _note(c.addTorrentMagnet(magnet.text)),
                  child: const Text('Add magnet'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _downloadsHeader(AppController c) {
    final visible = _visibleTorrents(c);
    return Row(
      children: [
        Text('Downloads', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(width: 8),
        Text(
          '· ${visible.length}',
          style: Theme.of(context).textTheme.titleMedium
              ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
        const Spacer(),
        Text(
          'Click a torrent to expand or collapse it',
          style: Theme.of(context).textTheme.bodySmall
              ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
      ],
    );
  }

  List<Map<String, dynamic>> _visibleTorrents(AppController c) {
    return filterAndSortTorrents(
      torrents: c.torrents,
      query: search.text,
      sort: sort,
      reverse: reverseSort,
    );
  }

  List<Widget> _torrentList(AppController c, ColorScheme scheme) {
    final visible = _visibleTorrents(c);
    if (c.torrents.isEmpty) {
      return [const Text('No I2P torrents yet.')];
    }
    if (visible.isEmpty) {
      return [const Text('No torrents match that name.')];
    }
    return [
      for (var i = 0; i < visible.length; i++) ...[
        if (i > 0) const SizedBox(height: 10),
        _card(c, visible[i]),
      ],
    ];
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
    final paused = state == 'paused';
    final canExport = c.torrentMetainfoAvailable(item);
    return MenuAnchor(
      key: Key('torrent-menu-$id'),
      builder: (context, controller, _) {
        return GestureDetector(
          onSecondaryTapDown: (details) {
            controller.open(position: details.localPosition);
          },
          child: Card(
            key: Key('torrent-card-$id'),
            child: Padding(
              padding: expanded
                  ? const EdgeInsets.fromLTRB(16, 12, 14, 14)
                  : const EdgeInsets.fromLTRB(12, 8, 12, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: InkWell(
                          key: Key('torrent-toggle-$id'),
                          onTap: () => c.setTorrentExpanded(id, !expanded),
                          borderRadius: BorderRadius.circular(12),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 6),
                            child: Row(
                              children: [
                                Icon(
                                  expanded
                                      ? Icons.expand_less
                                      : Icons.expand_more,
                                  color: scheme.onSurfaceVariant,
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    '${item['name'] ?? id}',
                                    overflow: TextOverflow.ellipsis,
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleMedium,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                SizedBox(
                                  width: 148,
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(99),
                                    child: LinearProgressIndicator(
                                      value: (progress / 100).clamp(0, 1),
                                      minHeight: 7,
                                      color: _progressColor(scheme, state),
                                      backgroundColor:
                                          scheme.surfaceContainerHighest,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                SizedBox(
                                  width: 42,
                                  child: Text(
                                    '${progress.toStringAsFixed(0)}%',
                                    textAlign: TextAlign.right,
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodyMedium,
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Chip(
                                  visualDensity: VisualDensity.compact,
                                  label: Text(_stateLabel(state)),
                                  labelStyle: Theme.of(context)
                                      .textTheme
                                      .labelMedium
                                      ?.copyWith(color: chip.$2),
                                  side: BorderSide.none,
                                  backgroundColor: chip.$1,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton.icon(
                        key: Key('torrent-pause-$id'),
                        onPressed: () => c.setTorrentState(
                          id,
                          paused ? 'downloading' : 'paused',
                        ),
                        icon: Icon(
                          paused ? Icons.play_arrow : Icons.pause,
                          size: 18,
                        ),
                        label: Text(paused ? 'Resume' : 'Pause'),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton.icon(
                        key: Key('torrent-remove-$id'),
                        onPressed: () => c.removeTorrent(id),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: scheme.error,
                          side: BorderSide(
                            color: scheme.error.withValues(alpha: 0.5),
                          ),
                        ),
                        icon: const Icon(Icons.delete_outline, size: 18),
                        label: const Text('Remove'),
                      ),
                    ],
                  ),
                  if (expanded) ...[
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: _metric(
                            'Progress',
                            '${progress.toStringAsFixed(0)}%',
                          ),
                        ),
                        Expanded(child: _metric('Size', _formatSize(size))),
                        Expanded(child: _metric('Peers', '$peers')),
                        Expanded(child: _metric('Download', formatRate(down))),
                        Expanded(child: _metric('Upload', formatRate(up))),
                        Expanded(
                          child: _metric('Ratio', ratio.toStringAsFixed(2)),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 12,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          'Tracker  ${item['tracker'] ?? ''}',
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(color: scheme.onSurfaceVariant),
                        ),
                        if (error.isNotEmpty)
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.warning_amber_rounded,
                                size: 16,
                                color: scheme.tertiary,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                error,
                                key: Key('torrent-error-$id'),
                                style: Theme.of(context).textTheme.bodySmall
                                    ?.copyWith(color: scheme.onSurfaceVariant),
                              ),
                            ],
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
      menuChildren: [
        SubmenuButton(
          key: Key('torrent-menu-copy-$id'),
          menuChildren: [
            MenuItemButton(
              key: Key('torrent-copy-name-$id'),
              onPressed: () => _copyTorrentField('name', c.torrentName(item)),
              child: const Text('Name'),
            ),
            MenuItemButton(
              key: Key('torrent-copy-hash-$id'),
              onPressed: () =>
                  _copyTorrentField('info hash', c.torrentInfoHash(item)),
              child: const Text('Info hash'),
            ),
            MenuItemButton(
              key: Key('torrent-copy-magnet-$id'),
              onPressed: () =>
                  _copyTorrentField('magnet link', c.torrentMagnet(item)),
              child: const Text('Magnet link'),
            ),
          ],
          child: const Text('Copy'),
        ),
        MenuItemButton(
          key: Key('torrent-export-$id'),
          onPressed: canExport ? () => _exportTorrent(c, item) : null,
          child: Text(
            canExport
                ? 'Export .torrent…'
                : 'Export .torrent… (metadata pending)',
          ),
        ),
      ],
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

  Color _progressColor(ColorScheme scheme, String state) {
    switch (state) {
      case 'seeding':
        return scheme.tertiary;
      case 'paused':
        return scheme.outline;
      default:
        return scheme.primary;
    }
  }

  String _stateLabel(String state) {
    if (state.isEmpty) return 'Idle';
    return '${state[0].toUpperCase()}${state.substring(1)}';
  }

  Widget _metric(String label, String value) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: Theme.of(context).textTheme.labelSmall
              ?.copyWith(color: scheme.onSurfaceVariant),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.bodyMedium,
        ),
      ],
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
}

class _PathDialog extends StatefulWidget {
  const _PathDialog({
    required this.title,
    required this.label,
    required this.confirm,
    required this.initial,
  });

  final String title;
  final String label;
  final String confirm;
  final String initial;

  @override
  State<_PathDialog> createState() => _PathDialogState();
}

class _PathDialogState extends State<_PathDialog> {
  late final TextEditingController field;

  @override
  void initState() {
    super.initState();
    field = TextEditingController(text: widget.initial);
  }

  @override
  void dispose() {
    field.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        key: const Key('torrent-path-field'),
        controller: field,
        autofocus: true,
        decoration: InputDecoration(labelText: widget.label),
        onSubmitted: (value) => Navigator.pop(context, value),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const Key('torrent-path-confirm'),
          onPressed: () => Navigator.pop(context, field.text),
          child: Text(widget.confirm),
        ),
      ],
    );
  }
}
