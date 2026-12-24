import 'package:material_ui/material_ui.dart';

import 'app_controller.dart';
import 'models.dart';
import 'widgets.dart';

class DirectoryPage extends StatefulWidget {
  const DirectoryPage({
    super.key,
    required this.controller,
    this.embedded = false,
  });
  final AppController controller;
  final bool embedded;
  @override
  State<DirectoryPage> createState() => _DirectoryPageState();
}

class _DirectoryPageState extends State<DirectoryPage> {
  String query = '';
  String category = 'all';

  Future<void> _add(DirectorySite site) async {
    if (widget.controller.hosts.any((e) => e.host == site.host) ||
        widget.controller.demo) {
      await widget.controller.addDirectoryHost(site);
      return;
    }
    final dest = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Add ${site.host}'),
        content: TextField(
          controller: dest,
          decoration: const InputDecoration(
            labelText:
                'Destination (Base64 or leave blank if already subscribed)',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Add'),
          ),
        ],
      ),
    );
    if (ok == true) {
      try {
        await widget.controller.addDirectoryHost(site, destination: dest.text);
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text('$e')));
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final sites = widget.controller.directory.where((s) {
      final q = query.toLowerCase();
      final matchesQuery =
          q.isEmpty ||
          s.host.contains(q) ||
          s.description.toLowerCase().contains(q) ||
          s.name.toLowerCase().contains(q);
      final matchesCat = category == 'all' || s.category == category;
      return matchesQuery && matchesCat;
    }).toList();
    final cats = {'all', ...widget.controller.directory.map((e) => e.category)};
    final body = Column(
      children: [
        if (widget.embedded)
          const Align(
            alignment: Alignment.centerLeft,
            child: Text('I2P Directory'),
          ),
        if (widget.embedded) const SizedBox(height: 8),
        TextField(
          key: const Key('directory-search'),
          decoration: const InputDecoration(
            labelText: 'Search community sites',
          ),
          onChanged: (v) => setState(() => query = v),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final c in cats)
              ChoiceChip(
                label: Text(c),
                selected: category == c,
                onSelected: (_) => setState(() => category = c),
              ),
          ],
        ),
        const SizedBox(height: 16),
        Expanded(
          child: ListView.separated(
            itemCount: sites.length,
            separatorBuilder: (_, _) => const SizedBox(height: 14),
            itemBuilder: (context, i) {
              final site = sites[i];
              final known = widget.controller.hosts.any(
                (e) => e.host == site.host,
              );
              return Card(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        site.name,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 6),
                      Text(site.description),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          Chip(label: Text(site.category)),
                          FilledButton(
                            onPressed: () => widget.controller.run(
                              (api) => api.launchBrowser(
                                browserId: widget.controller.selectedBrowserId,
                                url: 'http://${site.host}/',
                                ephemeral: widget.controller.ephemeralBrowser,
                              ),
                            ),
                            child: const Text('Open in I2P Browser'),
                          ),
                          OutlinedButton(
                            key: Key('add-${site.host}'),
                            onPressed: known ? null : () => _add(site),
                            child: Text(
                              known ? 'In Addressbook' : 'Add to Addressbook',
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
    if (widget.embedded) return body;
    return PageFrame(
      title: 'Directory',
      subtitle: 'Community .i2p sites you can open or add to the addressbook.',
      child: body,
    );
  }
}
