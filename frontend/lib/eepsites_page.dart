import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'app_controller.dart';
import 'models.dart';
import 'widgets.dart';

class EepsitesPage extends StatefulWidget {
  const EepsitesPage({super.key, required this.controller});
  final AppController controller;

  @override
  State<EepsitesPage> createState() => _EepsitesPageState();
}

class _EepsitesPageState extends State<EepsitesPage> {
  int tab = 0;
  final Map<String, Map<String, dynamic>> stats = {};

  @override
  void initState() {
    super.initState();
    _loadStats();
  }

  Future<void> _loadStats() async {
    for (final site in widget.controller.eepsites) {
      try {
        stats[site.id] = await widget.controller.siteStats(site.id);
      } catch (_) {}
    }
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return PageFrame(
      title: 'Eepsites',
      subtitle: 'Host local sites on I2P and manage destination keys.',
      actions: [
        if (tab == 0)
          FilledButton.icon(
            key: const Key('create-eepsite'),
            onPressed: () => _createSite(context),
            icon: const Icon(Icons.add),
            label: const Text('Create Eepsite'),
          )
        else
          FilledButton.icon(
            key: const Key('generate-key'),
            onPressed: () => _generateKey(context),
            icon: const Icon(Icons.vpn_key_outlined),
            label: const Text('Generate Key File'),
          ),
      ],
      child: Column(
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: SegmentedButton<int>(
              segments: const [
                ButtonSegment(
                  value: 0,
                  label: Text('Sites'),
                  icon: Icon(Icons.language),
                ),
                ButtonSegment(
                  value: 1,
                  label: Text('Keys'),
                  icon: Icon(Icons.vpn_key),
                ),
              ],
              selected: {tab},
              onSelectionChanged: (v) => setState(() => tab = v.first),
            ),
          ),
          const SizedBox(height: 18),
          Expanded(child: tab == 0 ? _sites() : _keys()),
        ],
      ),
    );
  }

  Widget _sites() {
    final sites = widget.controller.eepsites;
    if (sites.isEmpty) {
      return const Padding(
        padding: EdgeInsets.only(top: 12),
        child: Text(
          'No eepsites yet. Create one to host a static folder or proxy a local app.',
        ),
      );
    }
    return ListView.separated(
      itemCount: sites.length,
      separatorBuilder: (_, _) => const SizedBox(height: 16),
      itemBuilder: (context, i) => _siteCard(sites[i]),
    );
  }

  Widget _siteCard(Eepsite site) {
    final st = stats[site.id] ?? {};
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    site.name,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                Chip(label: Text(site.running ? 'Running' : 'Stopped')),
                const SizedBox(width: 8),
                Switch(
                  key: Key('toggle-${site.id}'),
                  value: site.running,
                  onChanged: (v) =>
                      widget.controller.setEepsiteRunning(site.id, v),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (site.b32.isNotEmpty)
                  CopyChip(label: 'b32', value: site.b32),
                if (site.localUrl.isNotEmpty)
                  CopyChip(label: 'local', value: site.localUrl),
                Chip(label: Text('Hits ${st['hits'] ?? 0}')),
                Chip(label: Text('Bytes ${st['bytes'] ?? 0}')),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              site.mode == 'proxy'
                  ? 'Proxy  ·  127.0.0.1:${site.proxyPort}  ·  ${site.keys}'
                  : 'Folder  ·  ${site.root}  ·  ${site.keys}',
            ),
            if ((st['recent'] as List? ?? []).isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                'Recent requests',
                style: Theme.of(context).textTheme.labelLarge,
              ),
              for (final raw in (st['recent'] as List).take(4))
                Text(
                  _recentLine(raw),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
            ],
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (site.mode == 'static')
                  OutlinedButton.icon(
                    key: Key('edit-${site.id}'),
                    onPressed: () => _editSite(site),
                    icon: const Icon(Icons.edit_outlined),
                    label: const Text('Edit Site'),
                  ),
                if (site.mode == 'proxy')
                  OutlinedButton.icon(
                    key: Key('edit-${site.id}'),
                    onPressed: () => _editProxy(site),
                    icon: const Icon(Icons.edit_outlined),
                    label: const Text('Edit Site'),
                  ),
                OutlinedButton.icon(
                  key: Key('domain-${site.id}'),
                  onPressed: () => _domainHelper(
                    host: site.slug,
                    destination: site.destination,
                    keyName: site.keys,
                  ),
                  icon: const Icon(Icons.badge_outlined),
                  label: const Text('Register .i2p'),
                ),
                OutlinedButton.icon(
                  onPressed: () => widget.controller.run(
                    (api) => api.openEepsiteFolder(site.id),
                  ),
                  icon: const Icon(Icons.folder_open),
                  label: const Text('Open Folder'),
                ),
                OutlinedButton.icon(
                  onPressed: site.b32.isEmpty
                      ? null
                      : () => widget.controller.run(
                          (api) =>
                              api.launchBrowser(url: 'http://${site.b32}/'),
                        ),
                  icon: const Icon(Icons.open_in_browser),
                  label: const Text('Open in I2P Browser'),
                ),
                OutlinedButton.icon(
                  key: Key('delete-site-${site.id}'),
                  onPressed: () => _confirmDeleteSite(site),
                  icon: const Icon(Icons.delete_outline),
                  label: const Text('Delete'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  String _recentLine(dynamic raw) {
    if (raw is Map) {
      return '${raw['time'] ?? ''}  ${raw['method'] ?? ''}  ${raw['path'] ?? ''}  ${raw['status'] ?? ''}';
    }
    return '$raw';
  }

  Widget _keys() {
    final keys = widget.controller.keys;
    return Column(
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            key: const Key('import-key'),
            onPressed: () => _importKey(context),
            icon: const Icon(Icons.file_open_outlined),
            label: const Text('Import .dat'),
          ),
        ),
        const SizedBox(height: 16),
        Expanded(
          child: keys.isEmpty
              ? const Text('No destination key files yet.')
              : ListView.separated(
                  itemCount: keys.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 16),
                  itemBuilder: (context, i) => _keyCard(keys[i]),
                ),
        ),
      ],
    );
  }

  Widget _keyCard(DestKey key) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(key.name, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 12),
            if (key.error.isNotEmpty)
              Text(
                key.error,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            if (key.b32.isNotEmpty)
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  CopyChip(label: 'b32', value: key.b32),
                  ActionChip(
                    key: Key('copy-dest-${key.name}'),
                    avatar: const Icon(Icons.copy, size: 16),
                    label: const Text('Copy full destination'),
                    onPressed: () async {
                      await Clipboard.setData(
                        ClipboardData(text: key.destination),
                      );
                      if (mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Copied destination')),
                        );
                      }
                    },
                  ),
                ],
              ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: () => _domainHelper(
                    host: key.name.replaceAll('.dat', ''),
                    destination: key.destination,
                    keyName: key.name,
                  ),
                  icon: const Icon(Icons.badge_outlined),
                  label: const Text('Register .i2p'),
                ),
                OutlinedButton.icon(
                  key: Key('delete-key-${key.name}'),
                  onPressed: () => _confirmDeleteKey(key),
                  icon: const Icon(Icons.delete_outline),
                  label: const Text('Delete'),
                ),
              ],
            ),
          ],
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
    final selectedKey = ValueNotifier(
      widget.controller.keys.isEmpty ? '' : widget.controller.keys.first.name,
    );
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
                        const SizedBox(height: 8),
                        ValueListenableBuilder(
                          valueListenable: rewriteOrigin,
                          builder: (_, value, _) => SwitchListTile(
                            key: const Key('rewrite-origin'),
                            contentPadding: EdgeInsets.zero,
                            title: const Text('Rewrite Origin for local apps'),
                            subtitle: const Text(
                              'Send Host, Origin, and Referer as the local upstream so apps like Chibisafe accept I2P logins.',
                            ),
                            value: value,
                            onChanged: (v) => rewriteOrigin.value = v,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                ValueListenableBuilder(
                  valueListenable: generate,
                  builder: (_, value, _) => Column(
                    children: [
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Generate a new .dat key file'),
                        value: value,
                        onChanged: (v) => generate.value = v,
                      ),
                      if (!value)
                        DropdownButtonFormField<String>(
                          initialValue: selectedKey.value.isEmpty
                              ? null
                              : selectedKey.value,
                          items: [
                            for (final k in widget.controller.keys)
                              DropdownMenuItem(
                                value: k.name,
                                child: Text(k.name),
                              ),
                          ],
                          onChanged: (v) => selectedKey.value = v ?? '',
                        ),
                    ],
                  ),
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
      await widget.controller.createEepsite({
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
      await _loadStats();
    }
  }

  Future<void> _editProxy(Eepsite site) async {
    final rewrite = ValueNotifier(site.rewriteOrigin);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        key: const Key('eepsite-proxy-editor'),
        title: Text('Edit ${site.name}'),
        content: SizedBox(
          width: 460,
          child: ValueListenableBuilder(
            valueListenable: rewrite,
            builder: (_, value, _) => SwitchListTile(
              key: const Key('rewrite-origin-edit'),
              contentPadding: EdgeInsets.zero,
              title: const Text('Rewrite Origin for local apps'),
              subtitle: const Text(
                'Rewrite Host, Origin, Referer, redirects, and cookies so reverse-proxied apps work over .b32.i2p.',
              ),
              value: value,
              onChanged: (v) => rewrite.value = v,
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const Key('confirm-edit-proxy'),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await widget.controller.setEepsiteRewriteOrigin(site.id, rewrite.value);
    }
  }

  Future<void> _editSite(Eepsite site) async {
    await showDialog<void>(
      context: context,
      builder: (ctx) =>
          _StudioDialog(controller: widget.controller, site: site),
    );
    await _loadStats();
  }

  Future<void> _domainHelper({
    required String host,
    required String destination,
    String keyName = '',
  }) async {
    Map<String, dynamic> helper;
    try {
      helper = await widget.controller.domainHelper(
        host: host,
        destination: destination,
        key: destination.isEmpty ? keyName : '',
      );
    } catch (e) {
      helper = {
        'payload': '$host=$destination',
        'reg': 'http://reg.i2p/',
        'stats': 'http://stats.i2p/',
        'helper': '$e',
      };
    }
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
                    onPressed: () => widget.controller.run(
                      (api) => api.launchBrowser(
                        url: '${helper['reg'] ?? 'http://reg.i2p/'}',
                      ),
                    ),
                    child: const Text('Open reg.i2p'),
                  ),
                  OutlinedButton(
                    onPressed: () => widget.controller.run(
                      (api) => api.launchBrowser(
                        url: '${helper['stats'] ?? 'http://stats.i2p/'}',
                      ),
                    ),
                    child: const Text('Open stats.i2p'),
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
      await widget.controller.generateKey(name.text.trim());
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
      await widget.controller.run((api) async {
        await api.importKey(path.text.trim(), name: name.text.trim());
      });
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
    if (ok == true) await widget.controller.deleteEepsite(site.id);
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
    if (ok == true) await widget.controller.deleteKey(key.name);
  }
}

class _StudioDialog extends StatefulWidget {
  const _StudioDialog({required this.controller, required this.site});
  final AppController controller;
  final Eepsite site;

  @override
  State<_StudioDialog> createState() => _StudioDialogState();
}

class _StudioDialogState extends State<_StudioDialog> {
  final path = TextEditingController(text: 'index.html');
  final body = TextEditingController();
  List<Map<String, dynamic>> files = [];
  bool loading = true;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    final tree = await widget.controller.siteTree(widget.site.id);
    files = _flatten(tree);
    body.text = await widget.controller.readSiteFile(
      widget.site.id,
      path.text.trim().isEmpty ? 'index.html' : path.text.trim(),
    );
    if (mounted) setState(() => loading = false);
  }

  List<Map<String, dynamic>> _flatten(
    Map<String, dynamic> node, [
    String prefix = '',
  ]) {
    final out = <Map<String, dynamic>>[];
    final kids = (node['children'] as List? ?? []).whereType<Map>();
    for (final kid in kids) {
      final map = Map<String, dynamic>.from(kid);
      out.add(map);
      if (map['dir'] == true) {
        out.addAll(_flatten(map, '${map['path']}'));
      }
    }
    return out;
  }

  Future<void> _open(String rel) async {
    path.text = rel;
    body.text = await widget.controller.readSiteFile(widget.site.id, rel);
    setState(() {});
  }

  Future<void> _prompt(
    String title,
    String label,
    Future<void> Function(String value) run,
  ) async {
    final field = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: field,
          decoration: InputDecoration(labelText: label),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('OK'),
          ),
        ],
      ),
    );
    if (ok == true && field.text.trim().isNotEmpty) {
      await run(field.text.trim());
      await _reload();
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Eepsite Studio · ${widget.site.name}'),
      content: SizedBox(
        width: 980,
        height: 560,
        child: loading
            ? const Center(child: CircularProgressIndicator())
            : Row(
                children: [
                  SizedBox(
                    width: 220,
                    child: Column(
                      children: [
                        Wrap(
                          spacing: 6,
                          children: [
                            TextButton(
                              key: const Key('studio-new-file'),
                              onPressed: () => _prompt(
                                'New file',
                                'Path',
                                (v) => widget.controller.writeSiteFile(
                                  widget.site.id,
                                  v,
                                  '',
                                ),
                              ),
                              child: const Text('File'),
                            ),
                            TextButton(
                              onPressed: () => _prompt(
                                'New folder',
                                'Path',
                                (v) => widget.controller.studioAction({
                                  'id': widget.site.id,
                                  'action': 'mkdir',
                                  'path': v,
                                }),
                              ),
                              child: const Text('Folder'),
                            ),
                            TextButton(
                              onPressed: () => _prompt(
                                'Import asset',
                                'Local file path',
                                (v) => widget.controller.studioAction({
                                  'id': widget.site.id,
                                  'action': 'import',
                                  'source': v,
                                  'path': v.split('/').last,
                                }),
                              ),
                              child: const Text('Import'),
                            ),
                          ],
                        ),
                        Expanded(
                          child: ListView(
                            key: const Key('studio-tree'),
                            children: [
                              for (final file in files)
                                ListTile(
                                  dense: true,
                                  leading: Icon(
                                    file['dir'] == true
                                        ? Icons.folder_outlined
                                        : Icons.insert_drive_file_outlined,
                                    size: 18,
                                  ),
                                  title: Text('${file['path']}'),
                                  selected: path.text == '${file['path']}',
                                  onTap: file['dir'] == true
                                      ? null
                                      : () => _open('${file['path']}'),
                                  trailing: file['dir'] == true
                                      ? null
                                      : PopupMenuButton<String>(
                                          onSelected: (value) async {
                                            if (value == 'rename') {
                                              await _prompt(
                                                'Rename',
                                                'New path',
                                                (v) => widget.controller
                                                    .studioAction({
                                                      'id': widget.site.id,
                                                      'action': 'rename',
                                                      'path': file['path'],
                                                      'to': v,
                                                    }),
                                              );
                                            } else if (value == 'delete') {
                                              await widget.controller
                                                  .studioAction({
                                                    'id': widget.site.id,
                                                    'action': 'delete',
                                                    'path': file['path'],
                                                  });
                                              await _reload();
                                            }
                                          },
                                          itemBuilder: (_) => const [
                                            PopupMenuItem(
                                              value: 'rename',
                                              child: Text('Rename'),
                                            ),
                                            PopupMenuItem(
                                              value: 'delete',
                                              child: Text('Delete'),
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
                  const VerticalDivider(width: 16),
                  Expanded(
                    child: Column(
                      children: [
                        TextField(
                          controller: path,
                          decoration: const InputDecoration(labelText: 'File'),
                        ),
                        const SizedBox(height: 8),
                        Expanded(
                          child: TextField(
                            key: const Key('eepsite-editor'),
                            controller: body,
                            maxLines: null,
                            expands: true,
                            onChanged: (_) => setState(() {}),
                            decoration: const InputDecoration(
                              alignLabelWithHint: true,
                              labelText: 'Contents',
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const VerticalDivider(width: 16),
                  Expanded(
                    child: Card(
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: SingleChildScrollView(
                          key: const Key('eepsite-preview'),
                          child: SitePreview(
                            path: path.text,
                            source: body.text,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
      ),
      actions: [
        TextButton(
          onPressed: () async {
            body.text = await widget.controller.readSiteFile(
              widget.site.id,
              path.text.trim().isEmpty ? 'index.html' : path.text.trim(),
            );
            setState(() {});
          },
          child: const Text('Load'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const Key('save-eepsite-file'),
          onPressed: () async {
            await widget.controller.writeSiteFile(
              widget.site.id,
              path.text.trim().isEmpty ? 'index.html' : path.text.trim(),
              body.text,
            );
            if (context.mounted) Navigator.pop(context);
          },
          child: const Text('Save'),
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
    final lower = path.toLowerCase();
    if (lower.endsWith('.md') || lower.endsWith('.markdown')) {
      return _markdown(context, source);
    }
    if (lower.endsWith('.html') ||
        lower.endsWith('.htm') ||
        lower.endsWith('.css') ||
        source.contains('<')) {
      return _html(context, source);
    }
    return SelectableText(source);
  }

  Widget _markdown(BuildContext context, String text) {
    final lines = text.split('\n');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final line in lines)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text(
              line.replaceFirst(RegExp(r'^#{1,6}\s*'), ''),
              style: line.startsWith('#')
                  ? Theme.of(context).textTheme.titleLarge
                  : Theme.of(context).textTheme.bodyMedium,
            ),
          ),
      ],
    );
  }

  Widget _html(BuildContext context, String html) {
    final stripped = html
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
      return Text(
        stripped
            .replaceAll(RegExp(r'<[^>]+>'), ' ')
            .replaceAll(RegExp(r'\s+'), ' ')
            .trim(),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final m in blocks)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              m.group(2)!.replaceAll(RegExp(r'<[^>]+>'), '').trim(),
              style: switch (m.group(1)!.toLowerCase()) {
                'h1' || 'title' => Theme.of(context).textTheme.headlineSmall,
                'h2' => Theme.of(context).textTheme.titleLarge,
                'h3' => Theme.of(context).textTheme.titleMedium,
                _ => Theme.of(context).textTheme.bodyMedium,
              },
            ),
          ),
      ],
    );
  }
}
