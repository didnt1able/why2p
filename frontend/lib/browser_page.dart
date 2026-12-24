import 'package:material_ui/material_ui.dart';

import 'app_controller.dart';
import 'app_nav.dart';
import 'models.dart';
import 'widgets.dart';

class BrowserPage extends StatefulWidget {
  const BrowserPage({super.key, required this.controller});
  final AppController controller;
  @override
  State<BrowserPage> createState() => _BrowserPageState();
}

class _BrowserPageState extends State<BrowserPage> {
  String? health;
  String customKind = 'firefox';
  String? editingId;
  final nameCtrl = TextEditingController();
  final targetCtrl = TextEditingController();

  @override
  void dispose() {
    nameCtrl.dispose();
    targetCtrl.dispose();
    super.dispose();
  }

  String get _selectedId => widget.controller.selectedBrowserId;

  bool get _selectedBrowserNeedsIsolationWarning {
    for (final browser in widget.controller.browsers) {
      if (browser.id == _selectedId) return !browser.isolatesProxy;
    }
    return false;
  }

  void _fillCustom(CustomBrowser browser) {
    setState(() {
      editingId = browser.id;
      nameCtrl.text = browser.name;
      targetCtrl.text = browser.target;
      customKind = browser.kind;
    });
  }

  void _resetCustomForm() {
    setState(() {
      editingId = null;
      nameCtrl.clear();
      targetCtrl.clear();
      customKind = 'firefox';
    });
  }

  Future<void> _saveCustom() async {
    final name = nameCtrl.text.trim();
    final target = targetCtrl.text.trim();
    if (name.isEmpty || target.isEmpty) return;
    final looksLikePath = target.contains('/') || target.startsWith('.');
    await widget.controller.saveCustomBrowser(
      CustomBrowser(
        id: editingId ?? '',
        name: name,
        kind: customKind,
        path: looksLikePath ? target : '',
        flatpak: looksLikePath ? '' : target,
      ),
    );
    if (!mounted) return;
    _resetCustomForm();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.controller.webMode) {
      return _remoteAccessView(context);
    }
    final browsers = widget.controller.browsers;
    final custom = widget.controller.customBrowsers;
    final pac = widget.controller.status.proxies['pac'] ?? '';
    final scheme = Theme.of(context).colorScheme;
    return PageFrame(
      title: 'Browser',
      subtitle:
          'Launch an isolated I2P browser profile and copy the local proxies.',
      actions: [
        StatusPill(
          label: widget.controller.ephemeralBrowser
              ? 'Ephemeral sessions on'
              : 'Ephemeral sessions off',
          ok: widget.controller.ephemeralBrowser,
        ),
        TextButton(
          onPressed: () => AppNav.go(context, 'settings'),
          child: const Text('Change in Settings'),
        ),
        OutlinedButton(
          onPressed: () => widget.controller.run(
            (api) => api.launchBrowser(browserId: _selectedId, ephemeral: true),
          ),
          child: const Text('Launch ephemeral'),
        ),
        FilledButton.icon(
          onPressed: () => widget.controller.run(
            (api) => api.launchBrowser(
              browserId: _selectedId,
              ephemeral: widget.controller.ephemeralBrowser,
            ),
          ),
          icon: const Icon(Icons.open_in_browser),
          label: const Text('Launch I2P Browser'),
        ),
      ],
      child: ListView(
        key: const Key('browser-list'),
        children: [
          const Text(
            'Launches an isolated profile that sends traffic through the local I2P HTTP proxy. Firefox-family browsers get a leak-resistant user.js; Chromium-family browsers get a dedicated user-data-dir and proxy flags; qutebrowser gets an explicit content.proxy setting. Other generic browsers only receive HTTP_PROXY environment variables.',
          ),
          if (_selectedBrowserNeedsIsolationWarning) ...[
            const SizedBox(height: 12),
            Card(
              key: const Key('generic-browser-isolation-warning'),
              color: scheme.errorContainer,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text(
                  'This browser does not enforce full proxy or DNS isolation. Prefer Firefox, Chromium, or qutebrowser for I2P browsing.',
                  style: TextStyle(color: scheme.onErrorContainer),
                ),
              ),
            ),
          ],
          const SizedBox(height: 16),
          Text(
            'Detected browsers',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          if (browsers.isEmpty)
            const Text(
              'No supported browser detected. Install Firefox, LibreWolf, Zen, Brave, Chromium, or Chrome (including Flatpak), or add a custom browser below.',
            ),
          Card(
            child: Column(
              children: [
                for (final b in browsers)
                  ListTile(
                    key: Key('browser-tile-${b.id}'),
                    dense: true,
                    visualDensity: VisualDensity.compact,
                    leading: Icon(
                      _selectedId == b.id
                          ? Icons.radio_button_checked
                          : Icons.radio_button_off,
                    ),
                    title: Text(b.name),
                    trailing: Wrap(
                      spacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Chip(
                          visualDensity: VisualDensity.compact,
                          label: Text(b.sourceLabel),
                        ),
                        Chip(
                          visualDensity: VisualDensity.compact,
                          label: Text(b.kindLabel),
                        ),
                        if (!b.isolatesProxy)
                          Chip(
                            key: Key('browser-isolation-${b.id}'),
                            visualDensity: VisualDensity.compact,
                            label: const Text('Limited isolation'),
                          ),
                        if (b.source == 'custom')
                          IconButton(
                            tooltip: 'Edit custom browser',
                            onPressed: () {
                              final match = custom.where((c) => c.id == b.id);
                              if (match.isNotEmpty) _fillCustom(match.first);
                            },
                            icon: const Icon(Icons.edit_outlined),
                          ),
                      ],
                    ),
                    selected: _selectedId == b.id,
                    onTap: () => widget.controller.selectBrowser(b.id),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Card(
            key: const Key('custom-browser-card'),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    editingId == null
                        ? 'Custom browser'
                        : 'Edit custom browser',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Add a browser from any distro, AppImage, or Flatpak. It appears in the picker above after you save.',
                    style: Theme.of(context).textTheme.bodyMedium
                        ?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    key: const Key('custom-browser-name'),
                    controller: nameCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Display name',
                      hintText: 'My Browser',
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    key: const Key('custom-browser-target'),
                    controller: targetCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Binary, AppImage path, or Flatpak ID',
                      hintText: '/opt/browser/browser  or  org.mozilla.firefox',
                    ),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    key: Key('custom-browser-kind-$customKind'),
                    initialValue: customKind,
                    decoration: const InputDecoration(
                      labelText: 'Engine family',
                    ),
                    items: const [
                      DropdownMenuItem(
                        value: 'firefox',
                        child: Text('Firefox'),
                      ),
                      DropdownMenuItem(
                        value: 'chromium',
                        child: Text('Chromium'),
                      ),
                      DropdownMenuItem(
                        value: 'generic',
                        child: Text('Generic'),
                      ),
                    ],
                    onChanged: (value) {
                      if (value != null) setState(() => customKind = value);
                    },
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      FilledButton(
                        key: const Key('custom-browser-save'),
                        onPressed: _saveCustom,
                        child: Text(
                          editingId == null
                              ? 'Save custom browser'
                              : 'Update custom browser',
                        ),
                      ),
                      if (editingId != null)
                        OutlinedButton(
                          onPressed: _resetCustomForm,
                          child: const Text('Cancel'),
                        ),
                    ],
                  ),
                  if (custom.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    Text(
                      'Saved custom browsers',
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    const SizedBox(height: 8),
                    ...custom.map(
                      (item) => ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(item.name),
                        subtitle: Text('${item.target} · ${item.kind}'),
                        trailing: Wrap(
                          spacing: 4,
                          children: [
                            IconButton(
                              tooltip: 'Edit',
                              onPressed: () => _fillCustom(item),
                              icon: const Icon(Icons.edit_outlined),
                            ),
                            IconButton(
                              key: Key('custom-browser-remove-${item.id}'),
                              tooltip: 'Remove',
                              onPressed: () => widget.controller
                                  .removeCustomBrowser(item.id),
                              icon: const Icon(Icons.delete_outline),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              CopyChip(
                label: 'HTTP proxy',
                value:
                    widget.controller.status.proxies['http'] ??
                    '127.0.0.1:4444',
              ),
              CopyChip(
                label: 'SOCKS5',
                value:
                    widget.controller.status.proxies['socks'] ??
                    '127.0.0.1:4447',
              ),
              if (pac.isNotEmpty) CopyChip(label: 'PAC', value: pac),
            ],
          ),
          const SizedBox(height: 12),
          OutlinedButton(
            onPressed: () async {
              final api = widget.controller.api;
              if (api == null) return;
              final result = await api.proxyHealth();
              setState(() => health = '${result['message']}');
            },
            child: const Text('Proxy health check'),
          ),
          if (health != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(health!),
            ),
        ],
      ),
    );
  }

  Widget _remoteAccessView(BuildContext context) {
    final httpProxy =
        widget.controller.status.proxies['http'] ?? '127.0.0.1:4444';
    final socks = widget.controller.status.proxies['socks'] ?? '127.0.0.1:4447';
    final sam = widget.controller.status.proxies['sam'] ?? '127.0.0.1:7656';
    final pageHost = Uri.base.host;
    final host = pageHost.isEmpty ||
            pageHost == '127.0.0.1' ||
            pageHost == 'localhost' ||
            pageHost == '::1'
        ? '<your-vps-host>'
        : pageHost;
    final tunnel =
        'ssh -N -L 4444:127.0.0.1:4444 -L 4447:127.0.0.1:4447 user@$host';
    return PageFrame(
      title: 'Proxy & Remote Access',
      subtitle:
          'Browse .i2p sites from your laptop by forwarding the container proxies over SSH.',
      child: ListView(
        key: const Key('browser-list'),
        children: [
          const Text(
            'The I2P HTTP and SOCKS5 proxies stay bound to localhost on the VPS. Open an SSH tunnel from your laptop, then point a browser at the forwarded ports.',
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              CopyChip(label: 'HTTP proxy', value: httpProxy),
              CopyChip(label: 'SOCKS5', value: socks),
              CopyChip(label: 'SAM', value: sam),
            ],
          ),
          const SizedBox(height: 16),
          Card(
            key: const Key('ssh-tunnel-card'),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'SSH tunnel from your laptop',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Run this on the machine where you browse, then set the browser HTTP proxy to 127.0.0.1:4444.',
                  ),
                  const SizedBox(height: 12),
                  CopyChip(label: 'ssh -L', value: tunnel),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          OutlinedButton(
            onPressed: () async {
              final api = widget.controller.api;
              if (api == null) return;
              final result = await api.proxyHealth();
              setState(() => health = '${result['message']}');
            },
            child: const Text('Proxy health check'),
          ),
          if (health != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(health!),
            ),
        ],
      ),
    );
  }
}
