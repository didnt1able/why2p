import 'package:material_ui/material_ui.dart';

import 'app_controller.dart';
import 'directory_page.dart';
import 'models.dart';
import 'widgets.dart';

class AddressbookPage extends StatefulWidget {
  const AddressbookPage({
    super.key,
    required this.controller,
    this.initialDirectory = false,
  });
  final AppController controller;
  final bool initialDirectory;

  @override
  State<AddressbookPage> createState() => _AddressbookPageState();
}

class _AddressbookPageState extends State<AddressbookPage> {
  final query = TextEditingController();
  final host = TextEditingController();
  final dest = TextEditingController();
  final subUrl = TextEditingController();
  String source = 'all';
  String sort = 'az';
  bool directoryTab = false;
  String? selectedHost;
  final Set<String> checked = {};

  @override
  void initState() {
    super.initState();
    directoryTab = widget.initialDirectory;
    query.text = widget.controller.hostQuery;
  }

  @override
  void didUpdateWidget(covariant AddressbookPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialDirectory != oldWidget.initialDirectory) {
      directoryTab = widget.initialDirectory;
    }
  }

  @override
  void dispose() {
    query.dispose();
    host.dispose();
    dest.dispose();
    subUrl.dispose();
    super.dispose();
  }

  String _sourceLabel(String raw) {
    switch (raw) {
      case 'subscription':
        return 'Subscription';
      case 'local':
        return 'Local';
      case 'hosts':
        return 'Manual';
      default:
        return raw.isEmpty ? 'Manual' : raw;
    }
  }

  bool _matchesSource(AddressEntry entry) {
    switch (source) {
      case 'subscriptions':
        return entry.source == 'subscription';
      case 'local':
        return entry.source == 'local';
      case 'manual':
        return entry.source == 'hosts' || entry.source == 'manual';
      default:
        return true;
    }
  }

  List<AddressEntry> get _visible {
    final items = [
      for (final entry in widget.controller.visibleHosts)
        if (_matchesSource(entry)) entry,
    ];
    items.sort((a, b) {
      final cmp = a.host.toLowerCase().compareTo(b.host.toLowerCase());
      return sort == 'za' ? -cmp : cmp;
    });
    return items;
  }

  AddressEntry? get _selected {
    final hostName = selectedHost;
    if (hostName == null) return null;
    for (final entry in widget.controller.hosts) {
      if (entry.host == hostName) return entry;
    }
    return null;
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
      if (mounted) {
        setState(() {
          checked.remove(entry.host);
          if (selectedHost == entry.host) selectedHost = null;
        });
      }
    }
  }

  Future<void> _open(String hostName) async {
    await widget.controller.run(
      (api) => api.launchBrowser(
        browserId: widget.controller.selectedBrowserId,
        url: 'http://$hostName/',
        ephemeral: widget.controller.ephemeralBrowser,
      ),
    );
  }

  String _shortDest(String dest) {
    if (dest.length <= 28) return dest;
    return '${dest.substring(0, 18)}…${dest.substring(dest.length - 4)}';
  }

  @override
  Widget build(BuildContext context) {
    final hosts = widget.controller.hosts;
    final subs = widget.controller.subscriptionUrls;
    return PageFrame(
      title: 'Addressbook',
      subtitle: 'Saved .i2p names, subscriptions and the community directory in one place.',
      actions: [
        StatusPill(
          label: '${hosts.length} entries · ${subs.length} subscriptions',
          ok: true,
        ),
        OutlinedButton.icon(
          key: const Key('update-subscriptions'),
          onPressed: () async {
            await widget.controller.saveSubscriptionList(subs);
            await widget.controller.refreshHosts();
            if (!context.mounted) return;
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Subscriptions updated')),
            );
          },
          icon: const Icon(Icons.refresh, size: 18),
          label: const Text('Update subscriptions'),
        ),
        FilledButton.icon(
          onPressed: () {
            setState(() => directoryTab = false);
            host.selection = TextSelection(
              baseOffset: 0,
              extentOffset: host.text.length,
            );
          },
          icon: const Icon(Icons.add),
          label: const Text('Add entry'),
        ),
      ],
      child: Column(
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: Wrap(
              spacing: 8,
              children: [
                ChoiceChip(
                  key: const Key('addressbook-tab-mine'),
                  label: Text('My addressbook  ${hosts.length}'),
                  selected: !directoryTab,
                  onSelected: (_) => setState(() => directoryTab = false),
                ),
                ChoiceChip(
                  key: const Key('addressbook-tab-directory'),
                  label: Text(
                    'Community directory  ${widget.controller.directory.length}',
                  ),
                  selected: directoryTab,
                  onSelected: (_) => setState(() => directoryTab = true),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: directoryTab
                ? DirectoryPage(controller: widget.controller, embedded: true)
                : _mine(context),
          ),
        ],
      ),
    );
  }

  Widget _mine(BuildContext context) {
    final rows = _visible;
    final selected = _selected;
    return LayoutBuilder(
      builder: (context, constraints) {
        final stacked = constraints.maxWidth < 920;
        final table = _table(context, rows);
        final rail = _rail(context, selected);
        if (stacked) {
          const railHeight = 200.0;
          const minTable = 420.0;
          if (constraints.maxHeight < minTable + railHeight + 12) {
            return ListView(
              children: [
                SizedBox(height: minTable, child: table),
                const SizedBox(height: 12),
                SizedBox(height: railHeight, child: rail),
              ],
            );
          }
          return Column(
            children: [
              Expanded(child: table),
              const SizedBox(height: 12),
              SizedBox(height: railHeight, child: rail),
            ],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: table),
            const SizedBox(width: 12),
            SizedBox(width: 320, child: rail),
          ],
        );
      },
    );
  }

  Widget _table(BuildContext context, List<AddressEntry> rows) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const Key('addressbook-search'),
                    controller: query,
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.search),
                      hintText: 'Search host or destination',
                      isDense: true,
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
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                for (final chip in const [
                  ('all', 'All'),
                  ('subscriptions', 'Subscriptions'),
                  ('local', 'Local'),
                  ('manual', 'Manual'),
                ])
                  FilterChip(
                    key: Key('addressbook-source-${chip.$1}'),
                    label: Text(chip.$2),
                    selected: source == chip.$1,
                    onSelected: (_) => setState(() => source = chip.$1),
                  ),
                DropdownButton<String>(
                  key: const Key('addressbook-sort'),
                  value: sort,
                  items: const [
                    DropdownMenuItem(value: 'az', child: Text('Sort: A-Z')),
                    DropdownMenuItem(value: 'za', child: Text('Sort: Z-A')),
                  ],
                  onChanged: (v) => setState(() => sort = v ?? 'az'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final table = Column(
                    children: [
                      _headerRow(),
                      const Divider(height: 1),
                      Expanded(
                        child: rows.isEmpty
                            ? Center(
                                child: Text(
                                  widget.controller.hosts.isEmpty
                                      ? 'No addressbook entries yet. Add a host on the right.'
                                      : 'No hosts match this search.',
                                  key: const Key('addressbook-empty'),
                                ),
                              )
                            : ListView.builder(
                                itemCount: rows.length,
                                itemBuilder: (context, i) => _row(rows[i]),
                              ),
                      ),
                    ],
                  );
                  if (constraints.maxWidth >= 560) return table;
                  return SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: SizedBox(
                      width: 560,
                      height: constraints.maxHeight,
                      child: table,
                    ),
                  );
                },
              ),
            ),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text('${checked.length} selected'),
                  TextButton(
                    onPressed: checked.isEmpty
                        ? null
                        : () => copyWithFeedback(
                            context,
                            checked.join('\n'),
                            message: 'Copied hosts',
                          ),
                    child: const Text('Copy hosts'),
                  ),
                  TextButton(
                    onPressed: checked.isEmpty
                        ? null
                        : () {
                            final lines = [
                              for (final entry in widget.controller.hosts)
                                if (checked.contains(entry.host))
                                  '${entry.host}=${entry.destination}',
                            ];
                            copyWithFeedback(
                              context,
                              lines.join('\n'),
                              message: 'Copied hosts.txt',
                            );
                          },
                    child: const Text('Export hosts.txt'),
                  ),
                  TextButton(
                    onPressed: checked.isEmpty
                        ? null
                        : () async {
                            for (final name in [...checked]) {
                              await widget.controller.deleteHost(name);
                            }
                            if (mounted) setState(checked.clear);
                          },
                    child: const Text('Delete'),
                  ),
                  Text(
                    'Showing ${rows.length} of ${widget.controller.hosts.length}',
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _headerRow() {
    final style = Theme.of(context).textTheme.labelSmall;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
      child: Row(
        children: [
          SizedBox(
            width: 36,
            child: Checkbox(
              value:
                  _visible.isNotEmpty &&
                  _visible.every((e) => checked.contains(e.host)),
              onChanged: (v) {
                setState(() {
                  if (v == true) {
                    checked.addAll(_visible.map((e) => e.host));
                  } else {
                    checked.removeAll(_visible.map((e) => e.host));
                  }
                });
              },
            ),
          ),
          Expanded(flex: 3, child: Text('HOST', style: style)),
          Expanded(flex: 4, child: Text('DESTINATION', style: style)),
          Expanded(flex: 2, child: Text('SOURCE', style: style)),
          const SizedBox(width: 132, child: Text('ACTIONS')),
        ],
      ),
    );
  }

  Widget _row(AddressEntry entry) {
    final selected = selectedHost == entry.host;
    return Material(
      color: selected
          ? Theme.of(context).colorScheme.primaryContainer
                .withValues(alpha: 0.45)
          : Colors.transparent,
      child: InkWell(
        onTap: () => setState(() => selectedHost = entry.host),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 4),
          child: Row(
            children: [
              SizedBox(
                width: 36,
                child: Checkbox(
                  value: checked.contains(entry.host),
                  onChanged: (v) {
                    setState(() {
                      if (v == true) {
                        checked.add(entry.host);
                      } else {
                        checked.remove(entry.host);
                      }
                    });
                  },
                ),
              ),
              Expanded(
                flex: 3,
                child: Text(entry.host, overflow: TextOverflow.ellipsis),
              ),
              Expanded(
                flex: 4,
                child: Text(
                  _shortDest(entry.destination),
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                ),
              ),
              Expanded(
                flex: 2,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Chip(
                    visualDensity: VisualDensity.compact,
                    label: Text(
                      _sourceLabel(entry.source),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ),
              SizedBox(
                width: 132,
                child: Row(
                  children: [
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: 'Copy destination',
                      onPressed: () => copyWithFeedback(
                        context,
                        entry.destination,
                        message: 'Copied destination',
                      ),
                      icon: const Icon(Icons.copy, size: 18),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: 'Open in I2P browser',
                      onPressed: () => _open(entry.host),
                      icon: const Icon(Icons.open_in_browser, size: 18),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      key: Key('delete-${entry.host}'),
                      tooltip: 'Delete ${entry.host}',
                      onPressed: () => _confirmDelete(entry),
                      icon: const Icon(Icons.delete_outline, size: 18),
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

  Widget _rail(BuildContext context, AddressEntry? selected) {
    final subs = widget.controller.subscriptionUrls;
    return ListView(
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: selected == null
                ? const Text('Select a host to inspect its destination.')
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              selected.host,
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                          ),
                          Chip(label: Text(_sourceLabel(selected.source))),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'DESTINATION',
                        style: Theme.of(context).textTheme.labelSmall,
                      ),
                      const SizedBox(height: 4),
                      SelectableText(
                        selected.destination,
                        style: const TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 12,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text('Source  ${_sourceLabel(selected.source)}'),
                      Text(
                        'Destination length  ${selected.destination.length} chars',
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          FilledButton.icon(
                            onPressed: () => _open(selected.host),
                            icon: const Icon(Icons.open_in_browser, size: 18),
                            label: const Text('Open in I2P Browser'),
                          ),
                          OutlinedButton.icon(
                            onPressed: () => copyWithFeedback(
                              context,
                              selected.destination,
                              message: 'Copied destination',
                            ),
                            icon: const Icon(Icons.copy, size: 18),
                            label: const Text('Copy destination'),
                          ),
                        ],
                      ),
                    ],
                  ),
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Add entry',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                TextField(
                  key: const Key('addressbook-add-host'),
                  controller: host,
                  decoration: const InputDecoration(
                    labelText: 'Host',
                    hintText: 'example.i2p',
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  key: const Key('addressbook-add-dest'),
                  controller: dest,
                  decoration: const InputDecoration(
                    labelText: 'Destination (Base64)',
                    hintText: 'Paste full destination',
                  ),
                ),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerRight,
                  child: FilledButton(
                    onPressed: () async {
                      await widget.controller.addHost(host.text, dest.text);
                      host.clear();
                      dest.clear();
                    },
                    child: const Text('Add to addressbook'),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Subscriptions',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                if (subs.isEmpty) const Text('No subscriptions yet.'),
                for (final url in subs)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    leading: const Icon(Icons.circle, size: 10),
                    title: Text(url, overflow: TextOverflow.ellipsis),
                    trailing: IconButton(
                      tooltip: 'Remove subscription',
                      onPressed: () => widget.controller.saveSubscriptionList([
                        for (final item in subs)
                          if (item != url) item,
                      ]),
                      icon: const Icon(Icons.delete_outline, size: 18),
                    ),
                  ),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        key: const Key('addressbook-sub-url'),
                        controller: subUrl,
                        decoration: const InputDecoration(
                          hintText: 'Add subscription URL',
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      onPressed: () async {
                        final url = subUrl.text.trim();
                        if (url.isEmpty) return;
                        await widget.controller.saveSubscriptionList([
                          ...subs,
                          url,
                        ]);
                        subUrl.clear();
                      },
                      child: const Text('Add'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
