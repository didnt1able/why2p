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
  String statusFilter = 'all';
  String categoryFilter = '';
  String trackerFilter = '';
  String inspectorTab = 'general';
  double inspectorExtent = 280;

  AppController get c => widget.controller;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final id = c.selectedTorrentId.isEmpty && c.torrents.isNotEmpty
          ? '${c.torrents.first['id']}'
          : c.selectedTorrentId;
      if (id.isNotEmpty) c.selectTorrent(id);
    });
  }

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

  Future<void> _chooseTorrentFile() async {
    final path = await _askPath(
      title: 'Open a .torrent file',
      label: '.torrent path',
      confirm: 'Add torrent',
    );
    if (path == null) return;
    await _note(c.addTorrentFile(path));
  }

  Future<void> _chooseSharePath() async {
    final path = await _askPath(
      title: 'Share a file or folder',
      label: 'File or folder to share',
      confirm: 'Create torrent',
    );
    if (path == null) return;
    await _note(c.createI2PTorrent(path));
  }

  Future<void> _addMagnet() async {
    magnet.clear();
    final value = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Add magnet'),
        content: TextField(
          key: const Key('torrent-magnet-field'),
          controller: magnet,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'magnet:?xt=urn:btih:…'),
          onSubmitted: (text) => Navigator.pop(ctx, text),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const Key('torrent-add-magnet-confirm'),
            onPressed: () => Navigator.pop(ctx, magnet.text),
            child: const Text('Add magnet'),
          ),
        ],
      ),
    );
    if (value == null) return;
    await _note(c.addTorrentMagnet(value));
  }

  Future<void> _dropTorrentFiles(List<DroppedPath> paths) async {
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

  Future<void> _dropSharePaths(List<DroppedPath> paths) async {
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

  String _torrentExportName(Map<String, dynamic> item) {
    var name = c.torrentName(item).trim();
    if (name.isEmpty) name = '${item['id'] ?? 'torrent'}';
    name = name.replaceAll('/', '_');
    if (!name.toLowerCase().endsWith('.torrent')) name = '$name.torrent';
    return name;
  }

  Future<void> _exportTorrent(Map<String, dynamic> item) async {
    if (!c.torrentMetainfoAvailable(item)) {
      await _note(Future.value('Torrent metadata is not available yet'));
      return;
    }
    final fileName = _torrentExportName(item);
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

  Future<void> _changeFolder() async {
    final path = await _askPath(
      title: 'Download folder',
      label: 'Download folder',
      confirm: 'Use folder',
      initial: c.torrentDownloadDir,
    );
    if (path == null) return;
    await c.setTorrentDownloadDir(path);
  }

  Future<void> _confirmRemove(String id) async {
    var deleteFiles = false;
    final item = c.torrentById(id);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setLocal) {
            return AlertDialog(
              key: const Key('torrent-remove-dialog'),
              title: const Text('Remove torrent'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Remove ${c.torrentName(item ?? {'id': id})}?'),
                  CheckboxListTile(
                    key: const Key('torrent-remove-delete-files'),
                    contentPadding: EdgeInsets.zero,
                    value: deleteFiles,
                    onChanged: (v) => setLocal(() => deleteFiles = v ?? false),
                    title: const Text('Also delete downloaded files'),
                    subtitle: const Text(
                      'Original source files used for in-place seeding are kept.',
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
                  key: const Key('torrent-remove-confirm'),
                  onPressed: () => Navigator.pop(ctx, true),
                  child: const Text('Remove'),
                ),
              ],
            );
          },
        );
      },
    );
    if (confirmed != true) return;
    await c.removeTorrent(id, deleteFiles: deleteFiles);
  }

  Future<void> _openLimits({String? id}) async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => _LimitsDialog(controller: c, torrentId: id),
    );
  }

  List<Map<String, dynamic>> _visible() {
    final filtered = [
      for (final item in c.torrents)
        if (_matches(item)) item,
    ];
    return filterAndSortTorrents(
      torrents: filtered,
      query: search.text,
      sort: sort,
      reverse: reverseSort,
    );
  }

  bool _matches(Map<String, dynamic> item) {
    final state = '${item['state'] ?? ''}'.toLowerCase();
    if (statusFilter == 'downloading' && state != 'downloading') return false;
    if (statusFilter == 'seeding' && state != 'seeding') return false;
    if (statusFilter == 'completed' &&
        state != 'completed' &&
        !(state == 'seeding' && ((item['progress'] as num?) ?? 0) >= 100)) {
      if (statusFilter == 'completed' && state != 'completed') return false;
    }
    if (statusFilter == 'paused' && state != 'paused') return false;
    if (statusFilter == 'checking' && state != 'checking') return false;
    if (statusFilter == 'queued' && state != 'queued') return false;
    if (statusFilter == 'active' &&
        (state == 'paused' || state == 'queued' || state == 'completed')) {
      return false;
    }
    if (categoryFilter.isNotEmpty &&
        '${item['category'] ?? 'Uncategorized'}' != categoryFilter) {
      return false;
    }
    if (trackerFilter.isNotEmpty) {
      final tracker = '${item['tracker'] ?? ''}';
      if (!tracker.contains(trackerFilter) && trackerFilter != tracker) {
        return false;
      }
    }
    return true;
  }

  Map<String, dynamic>? get _selected {
    final id = c.selectedTorrentId;
    return c.torrentById(id) ?? (c.torrents.isEmpty ? null : c.torrents.first);
  }

  @override
  Widget build(BuildContext context) {
    final layout = c.torrentsLayout;
    return PageFrame(
      title: 'Torrents',
      subtitle: 'I2P-only torrents over SAMv3 · peers stay on .i2p',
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
          label: Text(c.samReady ? 'SAM ready' : 'SAMv3 ${c.samEnabled ? 'starting' : 'off'}'),
        ),
        if (!c.samReady)
          TextButton(
            key: const Key('sam-enable'),
            onPressed: () => c.enableSam(),
            child: const Text('Enable SAMv3'),
          ),
      ],
      child: Column(
        key: Key('torrents-layout-$layout'),
        children: [
          Expanded(
            child: switch (layout) {
              'side' => _sideLayout(),
              'rail' => _railLayout(),
              _ => _classicLayout(),
            },
          ),
          _statusBar(),
        ],
      ),
    );
  }

  double _fittedInspectorHeight(double maxHeight, {double reserved = 350}) {
    final available = maxHeight - reserved;
    if (available >= inspectorExtent) return inspectorExtent;
    return available.clamp(140.0, inspectorExtent);
  }

  Widget _classicLayout() {
    return LayoutBuilder(
      builder: (context, constraints) {
        return Column(
          key: const Key('torrents-list'),
          children: [
            _toolbar(showLimits: true, showSearch: true),
            const SizedBox(height: 8),
            _filterPills(),
            const SizedBox(height: 8),
            Expanded(child: _transferTable()),
            _splitHandle(),
            SizedBox(
              height: _fittedInspectorHeight(constraints.maxHeight),
              child: _inspector(side: false),
            ),
          ],
        );
      },
    );
  }

  Widget _sideLayout() {
    return Column(
      key: const Key('torrents-list'),
      children: [
        _toolbar(showLimits: true, showSearch: false, compactAdd: true),
        const SizedBox(height: 8),
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final listWidth = constraints.maxWidth < 900 ? 240.0 : 320.0;
              return Row(
                children: [
                  SizedBox(width: listWidth, child: _compactList()),
                  const SizedBox(width: 10),
                  Expanded(child: _inspector(side: true)),
                ],
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _railLayout() {
    return LayoutBuilder(
      builder: (context, constraints) {
        return Column(
          key: const Key('torrents-list'),
          children: [
            _toolbar(showLimits: true, showSearch: true),
            const SizedBox(height: 8),
            Expanded(
              child: Row(
                children: [
                  SizedBox(width: 196, child: _filterRail()),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      children: [
                        Expanded(child: _transferTable()),
                        _splitHandle(),
                        SizedBox(
                          height: _fittedInspectorHeight(
                            constraints.maxHeight,
                            reserved: 120,
                          ).clamp(120, 320),
                          child: _inspector(side: false),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _toolbar({
    required bool showLimits,
    required bool showSearch,
    bool compactAdd = false,
  }) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        FilledButton.tonalIcon(
          key: const Key('torrent-add-magnet'),
          onPressed: _addMagnet,
          icon: const Icon(Icons.link, size: 18),
          label: const Text('Add magnet'),
        ),
        TorrentDropCard(
          key: const Key('torrent-drop-open'),
          onDropped: _dropTorrentFiles,
          onError: (error) =>
              _note(Future.value('Could not add torrent: ${torrentActionError(error)}')),
          builder: (hovering) => OutlinedButton.icon(
            key: const Key('torrent-choose-file'),
            onPressed: _chooseTorrentFile,
            icon: const Icon(Icons.add, size: 18),
            label: Text(
              hovering ? 'Drop .torrent file here' : 'Add .torrent',
              key: hovering ? const Key('torrent-drop-open-hint') : null,
            ),
          ),
        ),
        TorrentDropCard(
          key: const Key('torrent-drop-share'),
          onDropped: _dropSharePaths,
          onError: (error) =>
              _note(Future.value('Could not share: ${torrentActionError(error)}')),
          builder: (hovering) => OutlinedButton.icon(
            key: const Key('torrent-choose-share'),
            onPressed: _chooseSharePath,
            icon: const Icon(Icons.create_new_folder_outlined, size: 18),
            label: Text(
              hovering ? 'Drop file or folder to share' : 'Create',
              key: hovering ? const Key('torrent-drop-share-hint') : null,
            ),
          ),
        ),
        if (!compactAdd) ...[
          OutlinedButton.icon(
            key: const Key('torrent-resume-selected'),
            onPressed: _selected == null
                ? null
                : () => c.setTorrentState('${_selected!['id']}', 'downloading'),
            icon: const Icon(Icons.play_arrow, size: 18),
            label: const Text('Resume'),
          ),
          OutlinedButton.icon(
            key: const Key('torrent-pause-selected'),
            onPressed: _selected == null
                ? null
                : () => c.setTorrentState('${_selected!['id']}', 'paused'),
            icon: const Icon(Icons.pause, size: 18),
            label: const Text('Pause'),
          ),
          OutlinedButton.icon(
            key: const Key('torrent-recheck-selected'),
            onPressed: _selected == null
                ? null
                : () => c.recheckTorrent('${_selected!['id']}'),
            icon: const Icon(Icons.verified_outlined, size: 18),
            label: const Text('Recheck'),
          ),
        ],
        if (showLimits)
          OutlinedButton.icon(
            key: const Key('torrent-limits'),
            onPressed: () => _openLimits(),
            icon: const Icon(Icons.speed, size: 18),
            label: Text(compactAdd ? 'Global limits' : 'Limits'),
          ),
        if (!compactAdd)
          OutlinedButton.icon(
            key: const Key('torrent-remove-selected'),
            onPressed: _selected == null
                ? null
                : () => _confirmRemove('${_selected!['id']}'),
            icon: const Icon(Icons.delete_outline, size: 18),
            label: const Text('Remove'),
          ),
        if (showSearch)
          SizedBox(
            width: 220,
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
          width: 150,
          child: DropdownButtonFormField<TorrentSortField>(
            key: const Key('torrent-sort'),
            initialValue: sort,
            isDense: true,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Sort', isDense: true),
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
          tooltip: 'Reverse sort',
          onPressed: () => setState(() => reverseSort = !reverseSort),
          icon: Icon(reverseSort ? Icons.arrow_upward : Icons.arrow_downward),
        ),
        TextButton(
          key: const Key('torrent-folder-change'),
          onPressed: _changeFolder,
          child: Text(
            c.torrentDownloadDir.isEmpty
                ? 'Change folder'
                : 'Saving to ${c.torrentDownloadDir}',
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }

  Widget _filterPills() {
    final counts = _counts();
    Widget pill(String id, String label, int count) {
      final selected = statusFilter == id && categoryFilter.isEmpty;
      return Padding(
        padding: const EdgeInsets.only(right: 6),
        child: FilterChip(
          key: Key('torrent-filter-$id'),
          selected: selected,
          visualDensity: VisualDensity.compact,
          label: Text('$label $count'),
          onSelected: (_) => setState(() {
            statusFilter = id;
            categoryFilter = '';
            trackerFilter = '';
          }),
        ),
      );
    }

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          pill('all', 'All', counts['all'] ?? 0),
          pill('downloading', 'Downloading', counts['downloading'] ?? 0),
          pill('seeding', 'Seeding', counts['seeding'] ?? 0),
          pill('completed', 'Completed', counts['completed'] ?? 0),
          pill('paused', 'Paused', counts['paused'] ?? 0),
          pill('checking', 'Checking', counts['checking'] ?? 0),
          pill('queued', 'Queued', counts['queued'] ?? 0),
          for (final category in _categories())
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: FilterChip(
                key: Key('torrent-category-$category'),
                selected: categoryFilter == category,
                visualDensity: VisualDensity.compact,
                label: Text(category),
                onSelected: (_) => setState(() {
                  categoryFilter = categoryFilter == category ? '' : category;
                  statusFilter = 'all';
                }),
              ),
            ),
        ],
      ),
    );
  }

  Widget _filterRail() {
    final counts = _counts();
    Widget row(String key, String label, int count, VoidCallback onTap, bool selected) {
      return ListTile(
        key: Key(key),
        dense: true,
        selected: selected,
        title: Text(label, overflow: TextOverflow.ellipsis),
        trailing: Text('$count'),
        onTap: onTap,
      );
    }

    return Card(
      key: const Key('torrent-filter-rail'),
      child: ListView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: Text('STATUS'),
          ),
          row('torrent-filter-all', 'All', counts['all'] ?? 0, () {
            setState(() {
              statusFilter = 'all';
              categoryFilter = '';
              trackerFilter = '';
            });
          }, statusFilter == 'all' && categoryFilter.isEmpty && trackerFilter.isEmpty),
          row('torrent-filter-downloading', 'Downloading', counts['downloading'] ?? 0, () {
            setState(() {
              statusFilter = 'downloading';
              categoryFilter = '';
              trackerFilter = '';
            });
          }, statusFilter == 'downloading'),
          row('torrent-filter-seeding', 'Seeding', counts['seeding'] ?? 0, () {
            setState(() {
              statusFilter = 'seeding';
              categoryFilter = '';
              trackerFilter = '';
            });
          }, statusFilter == 'seeding'),
          row('torrent-filter-completed', 'Completed', counts['completed'] ?? 0, () {
            setState(() {
              statusFilter = 'completed';
              categoryFilter = '';
              trackerFilter = '';
            });
          }, statusFilter == 'completed'),
          row('torrent-filter-paused', 'Paused', counts['paused'] ?? 0, () {
            setState(() {
              statusFilter = 'paused';
              categoryFilter = '';
              trackerFilter = '';
            });
          }, statusFilter == 'paused'),
          row('torrent-filter-active', 'Active', counts['active'] ?? 0, () {
            setState(() {
              statusFilter = 'active';
              categoryFilter = '';
              trackerFilter = '';
            });
          }, statusFilter == 'active'),
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Text('CATEGORIES'),
          ),
          for (final category in _categories())
            row(
              'torrent-category-$category',
              category,
              c.torrents
                  .where((item) => '${item['category'] ?? 'Uncategorized'}' == category)
                  .length,
              () => setState(() {
                categoryFilter = category;
                statusFilter = 'all';
                trackerFilter = '';
              }),
              categoryFilter == category,
            ),
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Text('TRACKERS'),
          ),
          for (final tracker in _trackers())
            row(
              'torrent-tracker-$tracker',
              _trackerHost(tracker),
              c.torrents.where((item) => '${item['tracker']}' == tracker).length,
              () => setState(() {
                trackerFilter = tracker;
                statusFilter = 'all';
                categoryFilter = '';
              }),
              trackerFilter == tracker,
            ),
        ],
      ),
    );
  }

  Widget _compactList() {
    final visible = _visible();
    return Card(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 10, 10, 6),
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
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Wrap(
              spacing: 4,
              runSpacing: 4,
              children: [
                for (final entry in [
                  ('all', 'All'),
                  ('downloading', 'Downloading'),
                  ('seeding', 'Seeding'),
                  ('paused', 'Paused'),
                ])
                  FilterChip(
                    visualDensity: VisualDensity.compact,
                    selected: statusFilter == entry.$1,
                    label: Text('${entry.$2} ${_counts()[entry.$1] ?? 0}'),
                    onSelected: (_) => setState(() {
                      statusFilter = entry.$1;
                      categoryFilter = '';
                      trackerFilter = '';
                    }),
                  ),
              ],
            ),
          ),
          const Divider(height: 12),
          Expanded(
            child: ListView.builder(
              itemCount: visible.length,
              itemBuilder: (context, index) {
                final item = visible[index];
                final id = '${item['id']}';
                final selected = id == (_selected?['id'] ?? '');
                return _rowMenu(
                  item,
                  child: ListTile(
                    key: Key('torrent-card-$id'),
                    selected: selected,
                    title: Text('${item['name']}', overflow: TextOverflow.ellipsis),
                    subtitle: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        LinearProgressIndicator(
                          value: (((item['progress'] as num?) ?? 0) / 100).clamp(0, 1),
                          minHeight: 6,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${_pct(item)} · ${_size(item)} · ${_stateLabel('${item['state']}')}',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                    onTap: () => c.selectTorrent(id),
                  ),
                );
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(8),
            child: Text('${visible.length} torrents · ${c.activeTorrentCount} active'),
          ),
        ],
      ),
    );
  }

  Widget _transferTable() {
    final visible = _visible();
    final scheme = Theme.of(context).colorScheme;
    return Card(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final wide = constraints.maxWidth >= 860;
          final table = Column(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  border: Border(bottom: BorderSide(color: scheme.outlineVariant)),
                ),
                child: Row(
                  children: [
                    const Expanded(flex: 4, child: Text('Name')),
                    const SizedBox(width: 68, child: Text('Size')),
                    const SizedBox(width: 128, child: Text('Progress')),
                    const SizedBox(width: 108, child: Text('Status')),
                    if (wide) ...const [
                      SizedBox(width: 58, child: Text('Seeds')),
                      SizedBox(width: 58, child: Text('Peers')),
                      SizedBox(width: 84, child: Text('Down')),
                      SizedBox(width: 84, child: Text('Up')),
                      SizedBox(width: 48, child: Text('Ratio')),
                      SizedBox(width: 64, child: Text('ETA')),
                      SizedBox(width: 80, child: Text('Category')),
                    ],
                  ],
                ),
              ),
              Expanded(
                child: visible.isEmpty
                    ? const Center(child: Text('No I2P torrents yet.'))
                    : ListView.builder(
                        itemCount: visible.length,
                        itemBuilder: (context, index) {
                          final item = visible[index];
                          final id = '${item['id']}';
                          final selected = id == (_selected?['id'] ?? '');
                          return _rowMenu(
                            item,
                            child: InkWell(
                              key: Key('torrent-card-$id'),
                              onTap: () => c.selectTorrent(id),
                              child: Container(
                                color: selected
                                    ? scheme.primary.withValues(alpha: 0.12)
                                    : null,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 8,
                                ),
                                child: Row(
                                  children: [
                                    Expanded(
                                      flex: 4,
                                      child: Text(
                                        '${item['name']}',
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    SizedBox(width: 68, child: Text(_size(item))),
                                    SizedBox(
                                      width: 128,
                                      child: Row(
                                        children: [
                                          Expanded(
                                            child: LinearProgressIndicator(
                                              value: (((item['progress'] as num?) ?? 0) / 100)
                                                  .clamp(0, 1),
                                              minHeight: 7,
                                            ),
                                          ),
                                          const SizedBox(width: 6),
                                          SizedBox(
                                            width: 48,
                                            child: Text(
                                              _pct(item),
                                              textAlign: TextAlign.right,
                                              maxLines: 1,
                                              overflow: TextOverflow.clip,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    SizedBox(
                                      width: 108,
                                      child: Padding(
                                        padding: const EdgeInsets.only(left: 8),
                                        child: Text(_stateLabel('${item['state']}')),
                                      ),
                                    ),
                                    if (wide) ...[
                                      SizedBox(width: 58, child: Text(_seedLabel(item))),
                                      SizedBox(width: 58, child: Text(_peerLabel(item))),
                                      SizedBox(width: 84, child: Text(_tableRate(item['downSpeed']))),
                                      SizedBox(width: 84, child: Text(_tableRate(item['upSpeed']))),
                                      SizedBox(
                                        width: 48,
                                        child: Text(
                                          ((item['ratio'] as num?) ?? 0).toStringAsFixed(2),
                                        ),
                                      ),
                                      SizedBox(width: 64, child: Text(_eta(item))),
                                      SizedBox(
                                        width: 80,
                                        child: Text(
                                          '${item['category'] ?? ''}',
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      ),
              ),
            ],
          );
          final tableHeight = constraints.maxHeight < 120
              ? 120.0
              : constraints.maxHeight;
          Widget body = constraints.maxWidth >= 1080
              ? SizedBox(height: tableHeight, child: table)
              : SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: SizedBox(width: 1080, height: tableHeight, child: table),
                );
          if (constraints.maxHeight < 120) {
            body = SingleChildScrollView(child: body);
          }
          return body;
        },
      ),
    );
  }

  Widget _rowMenu(Map<String, dynamic> item, {required Widget child}) {
    final id = '${item['id']}';
    final paused = '${item['state']}' == 'paused';
    final canExport = c.torrentMetainfoAvailable(item);
    return MenuAnchor(
      key: Key('torrent-menu-$id'),
      builder: (context, controller, _) {
        return GestureDetector(
          onSecondaryTapDown: (details) {
            c.selectTorrent(id);
            controller.open(position: details.localPosition);
          },
          child: child,
        );
      },
      menuChildren: [
        MenuItemButton(
          key: Key('torrent-copy-name-$id'),
          onPressed: () => _copyTorrentField('name', c.torrentName(item)),
          child: const Text('Copy name'),
        ),
        MenuItemButton(
          key: Key('torrent-copy-hash-$id'),
          onPressed: () => _copyTorrentField('info hash', c.torrentInfoHash(item)),
          child: const Text('Copy info hash'),
        ),
        MenuItemButton(
          key: Key('torrent-copy-magnet-$id'),
          onPressed: () => _copyTorrentField('magnet link', c.torrentMagnet(item)),
          child: const Text('Copy magnet'),
        ),
        MenuItemButton(
          key: Key('torrent-export-$id'),
          onPressed: canExport ? () => _exportTorrent(item) : null,
          child: Text(
            canExport ? 'Export .torrent…' : 'Export .torrent… (metadata pending)',
          ),
        ),
        MenuItemButton(
          key: Key('torrent-pause-$id'),
          onPressed: () =>
              c.setTorrentState(id, paused ? 'downloading' : 'paused'),
          child: Text(paused ? 'Resume' : 'Pause'),
        ),
        MenuItemButton(
          onPressed: () => c.recheckTorrent(id),
          child: const Text('Force recheck'),
        ),
        MenuItemButton(
          onPressed: () => c.reannounceTorrent(id),
          child: const Text('Force reannounce'),
        ),
        MenuItemButton(
          onPressed: () => c.openTorrent(id),
          child: const Text('Open folder'),
        ),
        MenuItemButton(
          key: Key('torrent-remove-$id'),
          onPressed: () => _confirmRemove(id),
          child: const Text('Remove'),
        ),
      ],
    );
  }

  Widget _splitHandle() {
    return GestureDetector(
      onVerticalDragUpdate: (details) {
        setState(() {
          inspectorExtent = (inspectorExtent - details.delta.dy).clamp(160, 420);
        });
      },
      child: const MouseRegion(
        cursor: SystemMouseCursors.resizeRow,
        child: SizedBox(height: 8, child: Divider(height: 8)),
      ),
    );
  }

  Widget _inspector({required bool side}) {
    final item = _selected;
    if (item == null) {
      return const Card(child: Center(child: Text('Select a torrent')));
    }
    final id = '${item['id']}';
    final detail = c.torrentDetail(id);
    final tabs = side
        ? const ['overview', 'files', 'peers', 'trackers', 'limits']
        : const ['general', 'trackers', 'peers', 'files', 'pieces', 'limits'];
    final labels = {
      'general': 'General',
      'overview': 'Overview',
      'trackers': 'Trackers',
      'peers': 'Peers',
      'files': 'Files',
      'pieces': 'Pieces',
      'limits': 'Limits',
    };
    var tab = inspectorTab;
    if (!tabs.contains(tab)) tab = tabs.first;
    return Card(
      key: const Key('torrent-inspector'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '${item['name']}',
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                ),
                Text(_stateLabel('${item['state']}')),
                if (side) ...[
                  const SizedBox(width: 8),
                  TextButton(
                    onPressed: () => c.setTorrentState(
                      id,
                      '${item['state']}' == 'paused' ? 'downloading' : 'paused',
                    ),
                    child: Text('${item['state']}' == 'paused' ? 'Resume' : 'Pause'),
                  ),
                  TextButton(
                    onPressed: () => c.recheckTorrent(id),
                    child: const Text('Recheck'),
                  ),
                ],
              ],
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final name in tabs)
                  TextButton(
                    key: Key('torrent-tab-$name'),
                    onPressed: () => setState(() => inspectorTab = name),
                    child: Text(
                      labels[name]!,
                      style: TextStyle(
                        fontWeight: tab == name ? FontWeight.w700 : FontWeight.w400,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: switch (tab) {
                'files' => _filesTab(id, detail),
                'peers' => _peersTab(detail),
                'trackers' => _trackersTab(id, detail),
                'pieces' => _piecesTab(detail),
                'limits' => _limitsTab(item),
                'overview' => _overviewTab(item, detail),
                _ => _generalTab(item, detail),
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _generalTab(Map<String, dynamic> item, Map<String, dynamic> detail) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 720) {
          return ListView(
            children: [
              SizedBox(height: 180, child: _kvColumn(item)),
              _piecesTab(detail),
              SizedBox(
                height: 180,
                child: _filesTab('${item['id']}', detail, compact: true),
              ),
            ],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: _kvColumn(item)),
            const SizedBox(width: 12),
            Expanded(child: _piecesTab(detail)),
            const SizedBox(width: 12),
            Expanded(child: _filesTab('${item['id']}', detail, compact: true)),
          ],
        );
      },
    );
  }

  Widget _overviewTab(Map<String, dynamic> item, Map<String, dynamic> detail) {
    return ListView(
      children: [
        LinearProgressIndicator(
          value: (((item['progress'] as num?) ?? 0) / 100).clamp(0, 1),
        ),
        const SizedBox(height: 8),
        Text(
          '${_pct(item)} · ${_size(item)} · ${_rate(item['downSpeed'])} ↓ · ${_rate(item['upSpeed'])} ↑ · ETA ${_eta(item)} · ratio ${((item['ratio'] as num?) ?? 0).toStringAsFixed(2)}',
        ),
        const SizedBox(height: 12),
        _piecesTab(detail),
        const SizedBox(height: 12),
        SizedBox(height: 180, child: _filesTab('${item['id']}', detail)),
        const SizedBox(height: 12),
        SizedBox(height: 140, child: _limitsTab(item)),
        const SizedBox(height: 12),
        SizedBox(height: 140, child: _trackersTab('${item['id']}', detail)),
        const SizedBox(height: 12),
        SizedBox(height: 160, child: _peersTab(detail)),
      ],
    );
  }

  Widget _kvColumn(Map<String, dynamic> item) {
    Widget row(String k, String v) => Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        children: [
          SizedBox(width: 92, child: Text(k)),
          Expanded(child: Text(v, overflow: TextOverflow.ellipsis)),
        ],
      ),
    );
    return ListView(
      children: [
        row('Progress', '${_pct(item)} · ${_size(item)}'),
        row('Download', _rate(item['downSpeed'])),
        row('Upload', _rate(item['upSpeed'])),
        row('Share ratio', ((item['ratio'] as num?) ?? 0).toStringAsFixed(2)),
        row('ETA', _eta(item)),
        row('Seeds / peers', '${_seedLabel(item)} · ${_peerLabel(item)}'),
        row('Availability', '${item['availability'] ?? '—'}'),
        row('Save path', '${item['savePath'] ?? c.torrentDownloadDir}'),
        row('Info hash', c.torrentInfoHash(item)),
        row('Category', '${item['category'] ?? 'Uncategorized'}'),
      ],
    );
  }

  Widget _filesTab(String id, Map<String, dynamic> detail, {bool compact = false}) {
    final files = [
      for (final file in (detail['files'] as List? ?? []))
        if (file is Map) Map<String, dynamic>.from(file),
    ];
    if (files.isEmpty) return const Text('File list is not available yet.');
    return ListView(
      children: [
        if (!compact) const Text('Tick to download · priority High / Normal / Skip'),
        for (final file in files)
          Row(
            children: [
              Checkbox(
                key: Key('torrent-file-${file['index']}'),
                value: '${file['priority']}' != 'skip',
                onChanged: (v) => c.setTorrentFilePriority(
                  id,
                  (file['index'] as num?)?.toInt() ?? 0,
                  v == true ? 'normal' : 'skip',
                ),
              ),
              Expanded(
                child: Text('${file['path']}', overflow: TextOverflow.ellipsis),
              ),
              Flexible(
                child: Text(
                  formatBytes((file['size'] as num?)?.toInt() ?? 0),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                width: 56,
                child: LinearProgressIndicator(
                  value: (((file['progress'] as num?) ?? 0) / 100).clamp(0, 1),
                ),
              ),
              TextButton(
                onPressed: () => c.setTorrentFilePriority(
                  id,
                  (file['index'] as num?)?.toInt() ?? 0,
                  _nextPriority('${file['priority']}'),
                ),
                child: Text('${file['priority'] ?? 'normal'}'),
              ),
            ],
          ),
      ],
    );
  }

  Widget _peersTab(Map<String, dynamic> detail) {
    final peers = [
      for (final peer in (detail['peers'] as List? ?? []))
        if (peer is Map) Map<String, dynamic>.from(peer),
    ];
    if (peers.isEmpty) return const Text('No connected I2P peers.');
    return ListView(
      children: [
        for (final peer in peers)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(
              children: [
                Expanded(flex: 3, child: Text('${peer['dest']}', overflow: TextOverflow.ellipsis)),
                Expanded(flex: 2, child: Text('${peer['client']}', overflow: TextOverflow.ellipsis)),
                SizedBox(width: 44, child: Text('${((peer['progress'] as num?) ?? 0).toStringAsFixed(0)}%')),
                SizedBox(width: 32, child: Text('${peer['direction']}')),
                Flexible(child: Text(_rate(peer['rxRate']), overflow: TextOverflow.ellipsis)),
                Flexible(child: Text(_rate(peer['txRate']), overflow: TextOverflow.ellipsis)),
              ],
            ),
          ),
      ],
    );
  }

  Widget _trackersTab(String id, Map<String, dynamic> detail) {
    final trackers = [
      for (final tracker in (detail['trackers'] as List? ?? []))
        if (tracker is Map) Map<String, dynamic>.from(tracker),
    ];
    return Column(
      children: [
        Row(
          children: [
            TextButton(
              key: const Key('torrent-reannounce'),
              onPressed: () => c.reannounceTorrent(id),
              child: const Text('Reannounce'),
            ),
            TextButton(
              key: const Key('torrent-add-tracker'),
              onPressed: () async {
                final url = await _askPath(
                  title: 'Add I2P tracker',
                  label: 'Tracker URL (.i2p)',
                  confirm: 'Add tracker',
                );
                if (url == null || url.trim().isEmpty) return;
                try {
                  await c.addTorrentTracker(id, url.trim());
                } catch (error) {
                  await _note(Future.value(torrentActionError(error)));
                }
              },
              child: const Text('Add tracker'),
            ),
          ],
        ),
        Expanded(
          child: ListView(
            children: [
              for (final tracker in trackers)
                ListTile(
                  dense: true,
                  title: Text('${tracker['url']}', overflow: TextOverflow.ellipsis),
                  subtitle: Text('${tracker['status']} · ${tracker['peers'] ?? 0} peers'),
                  trailing: IconButton(
                    icon: const Icon(Icons.close, size: 16),
                    onPressed: () => c.removeTorrentTracker(id, '${tracker['url']}'),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _piecesTab(Map<String, dynamic> detail) {
    final pieces = detail['pieces'] is Map
        ? Map<String, dynamic>.from(detail['pieces'] as Map)
        : <String, dynamic>{};
    final avail = [
      for (final value in (pieces['availability'] as List? ?? []))
        (value as num?)?.toInt() ?? 0,
    ];
    final count = (pieces['count'] as num?)?.toInt() ?? avail.length;
    final have = (pieces['have'] as num?)?.toInt() ?? 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Pieces  $have of $count · ${formatBytes((pieces['pieceLength'] as num?)?.toInt() ?? 0)} each'),
        const SizedBox(height: 8),
        Wrap(
          spacing: 2,
          runSpacing: 2,
          children: [
            for (var i = 0; i < (avail.isEmpty ? 48 : avail.length); i++)
              Container(
                width: 10,
                height: 10,
                color: _pieceColor(avail.isEmpty ? 0 : avail[i], have, count, i),
              ),
          ],
        ),
      ],
    );
  }

  Widget _limitsTab(Map<String, dynamic> item) {
    final id = '${item['id']}';
    return ListView(
      children: [
        Text('Down / up limit: ${_limitLabel(item['downLimit'])} / ${_limitLabel(item['upLimit'])}'),
        Text('Seed ratio limit: ${item['seedRatio'] ?? 0}'),
        SwitchListTile(
          key: const Key('torrent-sequential'),
          contentPadding: EdgeInsets.zero,
          title: const Text('Sequential download'),
          value: item['sequential'] == true,
          onChanged: (v) => c.setPerTorrentLimits(id, sequential: v),
        ),
        TextButton(
          onPressed: () => _openLimits(id: id),
          child: const Text('Edit limits'),
        ),
      ],
    );
  }

  Widget _statusBar() {
    final session = c.torrentSession;
    final limits = c.torrentLimits;
    final alt = limits['altEnabled'] == true;
    return Container(
      key: const Key('torrent-status-bar'),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            TextButton(
              key: const Key('torrent-alt-limits'),
              onPressed: () => c.setGlobalTorrentLimits({'altEnabled': !alt}),
              child: Text(alt ? 'Speed limits: On' : 'Speed limits: Off'),
            ),
            const SizedBox(width: 12),
            Text('↓ ${_rate(session['downSpeed'] ?? _sum('downSpeed'))}'),
            const SizedBox(width: 12),
            Text('↑ ${_rate(session['upSpeed'] ?? _sum('upSpeed'))}'),
            const SizedBox(width: 12),
            Text('Peers: ${session['peers'] ?? _sum('peers')}'),
            const SizedBox(width: 24),
            Text('Free space: ${formatBytes((session['freeSpace'] as num?)?.toInt() ?? 0)}'),
            const SizedBox(width: 12),
            Text(c.samReady ? 'SAM session' : 'SAM offline'),
          ],
        ),
      ),
    );
  }

  Map<String, int> _counts() {
    int count(bool Function(Map<String, dynamic>) test) =>
        c.torrents.where(test).length;
    return {
      'all': c.torrents.length,
      'downloading': count((item) => item['state'] == 'downloading'),
      'seeding': count((item) => item['state'] == 'seeding'),
      'completed': count((item) => item['state'] == 'completed'),
      'paused': count((item) => item['state'] == 'paused'),
      'checking': count((item) => item['state'] == 'checking'),
      'queued': count((item) => item['state'] == 'queued'),
      'active': count(
        (item) =>
            item['state'] != 'paused' &&
            item['state'] != 'queued' &&
            item['state'] != 'completed',
      ),
    };
  }

  List<String> _categories() {
    final seen = <String>{};
    for (final item in c.torrents) {
      seen.add('${item['category'] ?? 'Uncategorized'}');
    }
    final out = seen.toList()..sort();
    return out;
  }

  List<String> _trackers() {
    final seen = <String>{};
    for (final item in c.torrents) {
      final tracker = '${item['tracker'] ?? ''}';
      if (tracker.isNotEmpty) seen.add(tracker);
    }
    return seen.toList()..sort();
  }

  String _trackerHost(String url) {
    return url.replaceFirst(RegExp(r'^https?://'), '').split('/').first;
  }

  String _pct(Map<String, dynamic> item) {
    final progress = ((item['progress'] as num?) ?? 0).toDouble();
    if (progress >= 100) return '100%';
    return '${progress.toStringAsFixed(1)}%';
  }

  String _tableRate(dynamic value) {
    final n = (value as num?)?.toDouble() ?? 0;
    if (n <= 0) return '—';
    if (n >= 1024 * 1024) {
      return '${(n / (1024 * 1024)).toStringAsFixed(1)} MB/s';
    }
    return '${(n / 1024).toStringAsFixed(0)} KB/s';
  }

  String _size(Map<String, dynamic> item) =>
      formatBytes(((item['size'] as num?) ?? 0).toInt());

  String _rate(dynamic value) {
    final n = (value as num?)?.toDouble() ?? 0;
    if (n <= 0) return '—';
    return formatRate(n);
  }

  String _eta(Map<String, dynamic> item) {
    final eta = (item['eta'] as num?)?.toInt() ?? -1;
    if (eta < 0) return '∞';
    if (eta == 0) return '—';
    final d = Duration(seconds: eta);
    if (d.inHours > 0) return '${d.inHours}h ${d.inMinutes.remainder(60)}m';
    return '${d.inMinutes}m ${d.inSeconds.remainder(60)}s';
  }

  String _seedLabel(Map<String, dynamic> item) {
    final seeds = item['seeds'] ?? 0;
    final total = item['seedsTotal'];
    return total == null ? '$seeds' : '$seeds ($total)';
  }

  String _peerLabel(Map<String, dynamic> item) {
    final peers = item['peers'] ?? 0;
    final total = item['peersTotal'];
    return total == null ? '$peers' : '$peers ($total)';
  }

  String _stateLabel(String state) {
    if (state.isEmpty) return 'Idle';
    return '${state[0].toUpperCase()}${state.substring(1)}';
  }

  String _limitLabel(dynamic value) {
    final n = (value as num?)?.toInt() ?? 0;
    if (n <= 0) return 'Unlimited';
    return formatRate(n.toDouble());
  }

  String _nextPriority(String current) {
    return switch (current) {
      'skip' => 'low',
      'low' => 'normal',
      'normal' => 'high',
      _ => 'skip',
    };
  }

  Color _pieceColor(int avail, int have, int count, int index) {
    final scheme = Theme.of(context).colorScheme;
    if (count > 0 && index < have) return scheme.primary;
    if (avail > 0) return scheme.tertiary;
    return scheme.surfaceContainerHighest;
  }

  num _sum(String key) {
    num total = 0;
    for (final item in c.torrents) {
      total += (item[key] as num?) ?? 0;
    }
    return total;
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

class _LimitsDialog extends StatefulWidget {
  const _LimitsDialog({required this.controller, this.torrentId});
  final AppController controller;
  final String? torrentId;

  @override
  State<_LimitsDialog> createState() => _LimitsDialogState();
}

class _LimitsDialogState extends State<_LimitsDialog> {
  late final TextEditingController down;
  late final TextEditingController up;
  late final TextEditingController ratio;

  @override
  void initState() {
    super.initState();
    final item = widget.torrentId == null
        ? widget.controller.torrentLimits
        : widget.controller.torrentById(widget.torrentId!) ?? {};
    down = TextEditingController(text: '${item['downLimit'] ?? 0}');
    up = TextEditingController(text: '${item['upLimit'] ?? 0}');
    ratio = TextEditingController(text: '${item['seedRatio'] ?? 0}');
  }

  @override
  void dispose() {
    down.dispose();
    up.dispose();
    ratio.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.torrentId == null ? 'Global limits' : 'Torrent limits'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: down,
            decoration: const InputDecoration(labelText: 'Download limit (B/s, 0 = unlimited)'),
          ),
          TextField(
            controller: up,
            decoration: const InputDecoration(labelText: 'Upload limit (B/s, 0 = unlimited)'),
          ),
          if (widget.torrentId != null)
            TextField(
              controller: ratio,
              decoration: const InputDecoration(labelText: 'Seed ratio limit (0 = off)'),
            ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () async {
            final d = int.tryParse(down.text.trim()) ?? 0;
            final u = int.tryParse(up.text.trim()) ?? 0;
            if (widget.torrentId == null) {
              await widget.controller.setGlobalTorrentLimits({
                'downLimit': d,
                'upLimit': u,
              });
            } else {
              await widget.controller.setPerTorrentLimits(
                widget.torrentId!,
                downLimit: d,
                upLimit: u,
                seedRatio: double.tryParse(ratio.text.trim()) ?? 0,
              );
            }
            if (context.mounted) Navigator.pop(context);
          },
          child: const Text('Save'),
        ),
      ],
    );
  }
}
