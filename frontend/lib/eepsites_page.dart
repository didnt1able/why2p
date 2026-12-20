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

  @override
  Widget build(BuildContext context) {
    return PageFrame(
      title: 'Eepsites',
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
                ButtonSegment(value: 0, label: Text('Sites'), icon: Icon(Icons.language)),
                ButtonSegment(value: 1, label: Text('Keys'), icon: Icon(Icons.vpn_key)),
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
        child: Text('No eepsites yet. Create one to host a static folder or proxy a local app.'),
      );
    }
    return ListView.separated(
      itemCount: sites.length,
      separatorBuilder: (_, _) => const SizedBox(height: 16),
      itemBuilder: (context, i) => _siteCard(sites[i]),
    );
  }

  Widget _siteCard(Eepsite site) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(site.name, style: Theme.of(context).textTheme.titleLarge),
                ),
                Chip(label: Text(site.running ? 'Running' : 'Stopped')),
                const SizedBox(width: 8),
                Switch(
                  key: Key('toggle-${site.id}'),
                  value: site.running,
                  onChanged: (v) => widget.controller.setEepsiteRunning(site.id, v),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (site.b32.isNotEmpty) CopyChip(label: 'b32', value: site.b32),
                if (site.localUrl.isNotEmpty) CopyChip(label: 'local', value: site.localUrl),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              site.mode == 'proxy'
                  ? 'Proxy  ·  127.0.0.1:${site.proxyPort}  ·  ${site.keys}'
                  : 'Folder  ·  ${site.root}  ·  ${site.keys}',
            ),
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
                OutlinedButton.icon(
                  onPressed: () => widget.controller.run((api) => api.openEepsiteFolder(site.id)),
                  icon: const Icon(Icons.folder_open),
                  label: const Text('Open Folder'),
                ),
                OutlinedButton.icon(
                  onPressed: site.b32.isEmpty
                      ? null
                      : () => widget.controller.run((api) => api.launchBrowser(url: 'http://${site.b32}/')),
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
            if (key.error.isNotEmpty) Text(key.error, style: const TextStyle(color: Colors.redAccent)),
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
                      await Clipboard.setData(ClipboardData(text: key.destination));
                      if (mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Copied destination')));
                      }
                    },
                  ),
                ],
              ),
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                key: Key('delete-key-${key.name}'),
                onPressed: () => _confirmDeleteKey(key),
                icon: const Icon(Icons.delete_outline),
                label: const Text('Delete'),
              ),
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
    final generate = ValueNotifier(true);
    final selectedKey = ValueNotifier(widget.controller.keys.isEmpty ? '' : widget.controller.keys.first.name);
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
                TextField(key: const Key('eepsite-name'), controller: name, decoration: const InputDecoration(labelText: 'Name')),
                const SizedBox(height: 12),
                ValueListenableBuilder(
                  valueListenable: mode,
                  builder: (_, value, _) => Column(
                    children: [
                      DropdownButtonFormField<String>(
                        initialValue: value,
                        items: const [
                          DropdownMenuItem(value: 'static', child: Text('Static folder')),
                          DropdownMenuItem(value: 'proxy', child: Text('Local port proxy')),
                        ],
                        onChanged: (v) => mode.value = v ?? 'static',
                      ),
                      const SizedBox(height: 12),
                      if (value == 'static')
                        TextField(controller: root, decoration: const InputDecoration(labelText: 'Folder (optional, starter index.html if empty)'))
                      else
                        TextField(controller: proxyPort, decoration: const InputDecoration(labelText: 'Local port on 127.0.0.1')),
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
                          initialValue: selectedKey.value.isEmpty ? null : selectedKey.value,
                          items: [
                            for (final k in widget.controller.keys) DropdownMenuItem(value: k.name, child: Text(k.name)),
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
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(key: const Key('confirm-create-eepsite'), onPressed: () => Navigator.pop(ctx, true), child: const Text('Create')),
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
        'start': true,
      });
    }
  }

  Future<void> _editSite(Eepsite site) async {
    final path = TextEditingController(text: 'index.html');
    final body = TextEditingController(text: await widget.controller.readSiteFile(site.id, 'index.html'));
    if (!mounted) return;
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Edit ${site.name}'),
        content: SizedBox(
          width: 640,
          height: 420,
          child: Column(
            children: [
              TextField(controller: path, decoration: const InputDecoration(labelText: 'File')),
              const SizedBox(height: 12),
              Expanded(
                child: TextField(
                  key: const Key('eepsite-editor'),
                  controller: body,
                  maxLines: null,
                  expands: true,
                  decoration: const InputDecoration(alignLabelWithHint: true, labelText: 'Contents'),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () async {
              body.text = await widget.controller.readSiteFile(site.id, path.text.trim().isEmpty ? 'index.html' : path.text.trim());
            },
            child: const Text('Load'),
          ),
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(key: const Key('save-eepsite-file'), onPressed: () => Navigator.pop(ctx, true), child: const Text('Save')),
        ],
      ),
    );
    if (saved == true) {
      await widget.controller.writeSiteFile(site.id, path.text.trim().isEmpty ? 'index.html' : path.text.trim(), body.text);
    }
  }

  Future<void> _generateKey(BuildContext context) async {
    final name = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Generate Key File'),
        content: TextField(key: const Key('key-name'), controller: name, decoration: const InputDecoration(labelText: 'Filename')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(key: const Key('confirm-generate-key'), onPressed: () => Navigator.pop(ctx, true), child: const Text('Generate')),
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
            TextField(controller: path, decoration: const InputDecoration(labelText: 'Existing .dat path')),
            TextField(controller: name, decoration: const InputDecoration(labelText: 'Save as (optional)')),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Import')),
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
        content: Text('Delete ${site.name}? The local web server and HTTP tunnel will be removed.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(key: const Key('confirm-delete-site'), onPressed: () => Navigator.pop(ctx, true), child: const Text('Delete')),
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
        content: Text('Delete ${key.name}? This cannot be undone if no backup exists.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(key: const Key('confirm-delete-key'), onPressed: () => Navigator.pop(ctx, true), child: const Text('Delete')),
        ],
      ),
    );
    if (ok == true) await widget.controller.deleteKey(key.name);
  }
}
