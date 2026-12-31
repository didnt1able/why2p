import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'app_controller.dart';
import 'models.dart';

const _tunnelTypes = [
  'client',
  'server',
  'http',
  'irc',
  'socks',
  'httpproxy',
  'udpclient',
  'udpserver',
];

class TunnelsPage extends StatefulWidget {
  const TunnelsPage({
    super.key,
    required this.controller,
    this.onOpenRawTunnels,
  });

  final AppController controller;
  final VoidCallback? onOpenRawTunnels;

  @override
  State<TunnelsPage> createState() => _TunnelsPageState();
}

class _TunnelsPageState extends State<TunnelsPage> {
  final _filter = TextEditingController();
  final _name = TextEditingController();
  final _host = TextEditingController();
  final _port = TextEditingController();
  final _keys = TextEditingController();
  final _dest = TextEditingController();
  final _inHops = TextEditingController();
  final _outHops = TextEditingController();
  final _inQty = TextEditingController();
  final _outQty = TextEditingController();

  String _category = 'All';
  String? _selectedName;
  String _originalName = '';
  String _type = 'client';
  bool _creating = false;
  bool _pendingEnabled = true;
  bool _dirty = false;
  bool _syncing = false;

  AppController get controller => widget.controller;

  @override
  void initState() {
    super.initState();
    final draft = controller.tunnelDraft;
    if (draft != null) {
      _restoreDraft(draft);
    }
    _filter.addListener(() {
      setState(() {});
      _rememberDraft();
    });
    for (final field in [
      _name,
      _host,
      _port,
      _keys,
      _dest,
      _inHops,
      _outHops,
      _inQty,
      _outQty,
    ]) {
      field.addListener(_markDirty);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      await controller.reloadTunnelInspector();
      if (!mounted) return;
      _ensureSelection();
    });
  }

  @override
  void dispose() {
    _rememberDraft();
    _filter.dispose();
    _name.dispose();
    _host.dispose();
    _port.dispose();
    _keys.dispose();
    _dest.dispose();
    _inHops.dispose();
    _outHops.dispose();
    _inQty.dispose();
    _outQty.dispose();
    super.dispose();
  }

  void _markDirty() {
    if (_syncing) return;
    final wasDirty = _dirty;
    _dirty = true;
    _rememberDraft();
    if (!wasDirty) setState(() {});
  }

  bool get _hasPendingEnabled {
    final selected = _selected;
    return selected != null && _pendingEnabled != selected.enabled;
  }

  void _restoreDraft(TunnelFormDraft draft) {
    _syncing = true;
    _filter.text = draft.filter;
    _category = draft.category;
    _selectedName = draft.selectedName;
    _originalName = draft.originalName;
    _type = _tunnelTypes.contains(draft.type) ? draft.type : 'client';
    _creating = draft.creating;
    _pendingEnabled = draft.pendingEnabled;
    _dirty = draft.dirty;
    _name.text = draft.name;
    _host.text = draft.host;
    _port.text = draft.port;
    _keys.text = draft.keys;
    _dest.text = draft.dest;
    _inHops.text = draft.inHops;
    _outHops.text = draft.outHops;
    _inQty.text = draft.inQty;
    _outQty.text = draft.outQty;
    _syncing = false;
  }

  void _rememberDraft() {
    if (!_creating && !_dirty && !_hasPendingEnabled) {
      controller.tunnelDraft = null;
      return;
    }
    controller.tunnelDraft = TunnelFormDraft(
      filter: _filter.text,
      category: _category,
      selectedName: _selectedName,
      originalName: _originalName,
      type: _type,
      creating: _creating,
      pendingEnabled: _pendingEnabled,
      dirty: _dirty,
      name: _name.text,
      host: _host.text,
      port: _port.text,
      keys: _keys.text,
      dest: _dest.text,
      inHops: _inHops.text,
      outHops: _outHops.text,
      inQty: _inQty.text,
      outQty: _outQty.text,
    );
  }

  void _clearDraft() {
    controller.tunnelDraft = null;
  }

  List<TunnelEntry> get _visible {
    final q = _filter.text.trim().toLowerCase();
    return [
      for (final tunnel in controller.tunnels)
        if (_matchesCategory(tunnel) && _matchesQuery(tunnel, q)) tunnel,
    ];
  }

  bool _matchesCategory(TunnelEntry tunnel) {
    switch (_category) {
      case 'Client':
        return _isClient(tunnel);
      case 'Server':
        return _isServerGroup(tunnel);
      case 'HTTP':
        return tunnel.type == 'http';
      default:
        return true;
    }
  }

  bool _matchesQuery(TunnelEntry tunnel, String q) {
    if (q.isEmpty) return true;
    final b32 = controller.resolveTunnelB32(tunnel);
    final hay = [
      tunnel.name,
      tunnel.type,
      tunnel.host,
      tunnel.address,
      tunnel.port,
      tunnel.destination,
      tunnel.keys,
      b32,
    ].join(' ').toLowerCase();
    return hay.contains(q);
  }

  bool _isClient(TunnelEntry tunnel) =>
      tunnel.type == 'client' || tunnel.type == 'udpclient';

  bool _isServerGroup(TunnelEntry tunnel) =>
      tunnel.type == 'server' ||
      tunnel.type == 'irc' ||
      tunnel.type == 'socks' ||
      tunnel.type == 'httpproxy' ||
      tunnel.type == 'udpserver';

  TunnelEntry? get _selected {
    if (_creating) return null;
    final name = _selectedName;
    if (name == null) return null;
    for (final tunnel in controller.tunnels) {
      if (tunnel.name == name) return tunnel;
    }
    return null;
  }

  void _ensureSelection() {
    if (_creating) return;
    final visible = _visible;
    if (_selectedName != null &&
        controller.tunnels.any((t) => t.name == _selectedName)) {
      if (!_dirty && !_hasPendingEnabled) {
        final current = controller.tunnels.firstWhere(
          (t) => t.name == _selectedName,
        );
        _loadEditor(current, creating: false);
      }
      return;
    }
    if (visible.isNotEmpty) {
      _selectTunnel(visible.first);
    } else if (controller.tunnels.isNotEmpty && _filter.text.isEmpty) {
      _selectTunnel(controller.tunnels.first);
    } else {
      setState(() {
        _selectedName = null;
      });
    }
  }

  void _selectTunnel(TunnelEntry tunnel) {
    setState(() {
      _creating = false;
      _selectedName = tunnel.name;
      _loadEditor(tunnel, creating: false);
    });
    _clearDraft();
  }

  void _loadEditor(TunnelEntry tunnel, {required bool creating}) {
    _syncing = true;
    _originalName = creating ? '' : tunnel.name;
    _type = _tunnelTypes.contains(tunnel.type) ? tunnel.type : 'client';
    _name.text = tunnel.name;
    _host.text = tunnel.host.isEmpty
        ? (tunnel.address.isEmpty ? '127.0.0.1' : tunnel.address)
        : tunnel.host;
    _port.text = tunnel.port;
    _keys.text = tunnel.keys;
    _dest.text = tunnel.destination;
    _inHops.text = tunnel.inboundLength.isEmpty ? '3' : tunnel.inboundLength;
    _outHops.text = tunnel.outboundLength.isEmpty ? '3' : tunnel.outboundLength;
    _inQty.text = tunnel.inboundQuantity.isEmpty ? '5' : tunnel.inboundQuantity;
    _outQty.text = tunnel.outboundQuantity.isEmpty
        ? '5'
        : tunnel.outboundQuantity;
    _pendingEnabled = tunnel.enabled;
    _dirty = false;
    _syncing = false;
  }

  void _startDraft({String type = 'client'}) {
    final draft = TunnelEntry(
      name: '',
      type: type,
      host: '127.0.0.1',
      address: '127.0.0.1',
      port: type == 'http' ? '8080' : '',
      keys: type == 'http' ? '' : '',
      inboundLength: '3',
      outboundLength: '3',
      inboundQuantity: '5',
      outboundQuantity: '5',
    );
    setState(() {
      _creating = true;
      _selectedName = null;
      _loadEditor(draft, creating: true);
    });
    _rememberDraft();
  }

  void _prefill(Map<String, dynamic> preset) {
    final raw = preset['tunnel'];
    if (raw is! Map || '${raw['name'] ?? ''}'.isEmpty) return;
    final entry = TunnelEntry.fromJson(Map<String, dynamic>.from(raw));
    final existing = controller.tunnels.where((t) => t.name == entry.name);
    setState(() {
      if (existing.isNotEmpty) {
        _creating = false;
        _selectedName = existing.first.name;
        _loadEditor(entry, creating: false);
        _originalName = existing.first.name;
        _pendingEnabled = existing.first.enabled;
        _dirty = true;
      } else {
        _creating = true;
        _selectedName = null;
        _loadEditor(entry, creating: true);
        _dirty = true;
      }
    });
    _rememberDraft();
  }

  void _discard() {
    if (_creating) {
      if (controller.tunnels.isNotEmpty) {
        _selectTunnel(
          _visible.isNotEmpty ? _visible.first : controller.tunnels.first,
        );
      } else {
        setState(() {
          _creating = false;
          _selectedName = null;
          _dirty = false;
        });
        _clearDraft();
      }
      return;
    }
    final selected = _selected;
    if (selected != null) {
      setState(() => _loadEditor(selected, creating: false));
      _clearDraft();
    }
  }

  String? _validate() {
    final name = _name.text.trim();
    if (name.isEmpty) return 'Tunnel name is required';
    if (name.contains(RegExp(r'[\[\]=\n]'))) {
      return 'Tunnel name contains invalid characters';
    }
    if (!_tunnelTypes.contains(_type)) return 'Unsupported tunnel type $_type';
    if (_port.text.trim().isEmpty) return 'Port is required';
    if ((_type == 'client' || _type == 'udpclient') &&
        _dest.text.trim().isEmpty) {
      return 'Destination is required';
    }
    if ((_type == 'server' ||
            _type == 'http' ||
            _type == 'irc' ||
            _type == 'udpserver') &&
        _host.text.trim().isEmpty) {
      return 'Host is required';
    }
    return null;
  }

  TunnelEntry _draftEntry() {
    final selected = _selected;
    return TunnelEntry(
      name: _name.text.trim(),
      type: _type,
      address: selected?.address.isNotEmpty == true
          ? selected!.address
          : '127.0.0.1',
      host: _host.text.trim(),
      port: _port.text.trim(),
      destination: _dest.text.trim(),
      destinationPort: selected?.destinationPort ?? '',
      keys: _keys.text.trim(),
      inport: selected?.inport ?? '',
      accessList: selected?.accessList ?? '',
      inboundLength: _inHops.text.trim(),
      outboundLength: _outHops.text.trim(),
      inboundQuantity: _inQty.text.trim(),
      outboundQuantity: _outQty.text.trim(),
      signatureType: selected?.signatureType ?? '',
      b32: selected?.b32 ?? '',
      enabled: selected?.enabled ?? true,
    );
  }

  Future<void> _save() async {
    final error = _validate();
    if (error != null) {
      _showFeedback(error);
      return;
    }
    final entry = _draftEntry();
    final msg = await controller.saveTunnel(
      entry,
      originalName: _creating ? '' : _originalName,
    );
    if (!mounted) return;
    setState(() {
      _creating = false;
      _selectedName = entry.name;
      _dirty = false;
    });
    final saved = controller.tunnels.where((t) => t.name == entry.name);
    if (saved.isNotEmpty) {
      _loadEditor(saved.first, creating: false);
    }
    _clearDraft();
    _showFeedback(msg);
    if (!controller.demo) {
      await Future<void>.delayed(const Duration(milliseconds: 800));
      if (!mounted) return;
      await controller.reloadTunnelInspector();
      if (!mounted) return;
      _ensureSelection();
    }
  }

  Future<void> _applyEnabled() async {
    final selected = _selected;
    if (selected == null) return;
    final msg = await controller.setTunnelEnabled(selected, _pendingEnabled);
    if (!mounted) return;
    setState(() {});
    _clearDraft();
    _showFeedback(msg);
  }

  Future<void> _refresh() async {
    await controller.reloadTunnelInspector();
    if (!mounted) return;
    _ensureSelection();
    _showFeedback('Tunnels refreshed');
  }

  Future<void> _confirmDelete() async {
    final selected = _selected;
    if (selected == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete tunnel'),
        content: Text(
          'Remove ${selected.name} from tunnels.conf? This cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const Key('confirm-delete-tunnel'),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    final msg = await controller.deleteTunnelNamed(selected.name);
    if (!mounted) return;
    setState(() {
      _selectedName = null;
      _creating = false;
    });
    _clearDraft();
    _ensureSelection();
    _showFeedback(msg);
  }

  Future<void> _copyB32(String b32) async {
    await Clipboard.setData(ClipboardData(text: b32));
    _showFeedback('Copied $b32');
  }

  Future<void> _openB32(String b32) async {
    final url = 'http://$b32/';
    if (controller.demo) {
      _showFeedback('Opening $url');
      return;
    }
    await controller.openI2PUrl(url);
    _showFeedback('Opening $url');
  }

  void _showFeedback(String message) {
    if (!mounted || message.isEmpty) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.clearSnackBars();
    messenger.showSnackBar(SnackBar(content: Text(message)));
  }

  String _presetState(Map<String, dynamic> preset) {
    final raw = preset['tunnel'];
    final name = raw is Map ? '${raw['name'] ?? ''}' : '';
    if (raw is! Map || name.isEmpty) {
      return controller.status.config.sam.enabled ? 'Enabled' : 'Disabled';
    }
    for (final tunnel in controller.tunnels) {
      if (tunnel.name == name) {
        return tunnel.enabled ? 'Enabled' : 'Disabled';
      }
    }
    return 'Not installed';
  }

  @override
  Widget build(BuildContext context) {
    final selected = _selected;
    if (!_creating &&
        selected == null &&
        controller.tunnels.isNotEmpty &&
        _selectedName == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _ensureSelection();
      });
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _Header(
            controller: controller,
            onOpenRawTunnels: widget.onOpenRawTunnels,
          ),
          const SizedBox(height: 16),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final stacked = constraints.maxWidth < 820;
                final master = _MasterPane(
                  controller: controller,
                  filter: _filter,
                  category: _category,
                  visible: _visible,
                  selectedName: _creating ? null : _selectedName,
                  onCategory: (value) => setState(() {
                    _category = value;
                    _rememberDraft();
                  }),
                  onSelect: _selectTunnel,
                  presetState: _presetState,
                  onApplyPreset: (preset) async {
                    final msg = await controller.applyTunnelPreset(preset);
                    if (!mounted) return;
                    final raw = preset['tunnel'];
                    if (raw is Map) {
                      final name = '${raw['name'] ?? ''}';
                      final match = controller.tunnels.where(
                        (t) => t.name == name,
                      );
                      if (match.isNotEmpty) _selectTunnel(match.first);
                    }
                    _showFeedback(msg);
                    if (!controller.demo) {
                      await Future<void>.delayed(
                        const Duration(milliseconds: 800),
                      );
                      if (!mounted) return;
                      await controller.reloadTunnelInspector();
                      if (!mounted) return;
                      _ensureSelection();
                    }
                  },
                  onPrefillPreset: _prefill,
                  onAddTunnel: () => _startDraft(),
                  onAddHttp: () => _startDraft(type: 'http'),
                );
                final detail = _DetailPane(
                  controller: controller,
                  selected: selected,
                  creating: _creating,
                  pendingEnabled: _pendingEnabled,
                  name: _name,
                  host: _host,
                  port: _port,
                  keys: _keys,
                  dest: _dest,
                  inHops: _inHops,
                  outHops: _outHops,
                  inQty: _inQty,
                  outQty: _outQty,
                  type: _type,
                  onType: (value) => setState(() {
                    _type = value;
                    _dirty = true;
                    _rememberDraft();
                  }),
                  onEnabled: (value) => setState(() {
                    _pendingEnabled = value;
                    _rememberDraft();
                  }),
                  onApply: _applyEnabled,
                  onRefresh: _refresh,
                  onDelete: _confirmDelete,
                  onCopy: _copyB32,
                  onOpen: _openB32,
                  onDiscard: _discard,
                  onSave: _save,
                  onAddTunnel: () => _startDraft(),
                  onAddHttp: () => _startDraft(type: 'http'),
                );
                if (stacked) {
                  return Column(
                    children: [
                      SizedBox(
                        height: constraints.maxHeight * 0.46,
                        child: master,
                      ),
                      const SizedBox(height: 12),
                      Expanded(child: detail),
                    ],
                  );
                }
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(
                      width: constraints.maxWidth < 1100 ? 320 : 420,
                      child: master,
                    ),
                    const SizedBox(width: 16),
                    Expanded(child: detail),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.controller, this.onOpenRawTunnels});
  final AppController controller;
  final VoidCallback? onOpenRawTunnels;

  @override
  Widget build(BuildContext context) {
    final running = controller.status.process.state == 'running';
    final count = controller.tunnels.length;
    final scheme = Theme.of(context).colorScheme;
    return Wrap(
      spacing: 12,
      runSpacing: 10,
      crossAxisAlignment: WrapCrossAlignment.center,
      alignment: WrapAlignment.spaceBetween,
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Tunnels',
                style: Theme.of(context).textTheme.headlineMedium,
              ),
              const SizedBox(height: 4),
              Text(
                'Select a tunnel on the left to inspect and edit here. Changes apply without a dialog.',
                style: Theme.of(context).textTheme.bodyMedium
                    ?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Container(
              key: const Key('tunnels-status-pill'),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerLow,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: running ? const Color(0xFF3DDC97) : scheme.outline,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '${running ? 'Router running' : 'Router ${controller.status.process.state}'} · $count tunnel${count == 1 ? '' : 's'}',
                  ),
                ],
              ),
            ),
            OutlinedButton.icon(
              key: const Key('raw-tunnels-jump'),
              onPressed: onOpenRawTunnels,
              icon: const Icon(Icons.code, size: 18),
              label: const Text('Raw tunnels.conf'),
            ),
          ],
        ),
      ],
    );
  }
}

class _MasterPane extends StatelessWidget {
  const _MasterPane({
    required this.controller,
    required this.filter,
    required this.category,
    required this.visible,
    required this.selectedName,
    required this.onCategory,
    required this.onSelect,
    required this.presetState,
    required this.onApplyPreset,
    required this.onPrefillPreset,
    required this.onAddTunnel,
    required this.onAddHttp,
  });

  final AppController controller;
  final TextEditingController filter;
  final String category;
  final List<TunnelEntry> visible;
  final String? selectedName;
  final ValueChanged<String> onCategory;
  final ValueChanged<TunnelEntry> onSelect;
  final String Function(Map<String, dynamic>) presetState;
  final Future<void> Function(Map<String, dynamic>) onApplyPreset;
  final ValueChanged<Map<String, dynamic>> onPrefillPreset;
  final VoidCallback onAddTunnel;
  final VoidCallback onAddHttp;

  @override
  Widget build(BuildContext context) {
    final clients = [
      for (final t in visible)
        if (t.type == 'client' || t.type == 'udpclient') t,
    ];
    final servers = [
      for (final t in visible)
        if (t.type == 'server' ||
            t.type == 'irc' ||
            t.type == 'socks' ||
            t.type == 'httpproxy' ||
            t.type == 'udpserver')
          t,
    ];
    final https = [
      for (final t in visible)
        if (t.type == 'http') t,
    ];
    final showClients = category == 'All' || category == 'Client';
    final showServers = category == 'All' || category == 'Server';
    final showHttp = category == 'All' || category == 'HTTP';
    final noneMatch =
        visible.isEmpty &&
        (controller.tunnels.isNotEmpty || filter.text.trim().isNotEmpty);

    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
        child: Column(
          children: [
            TextField(
              key: const Key('tunnel-filter'),
              controller: filter,
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'Filter tunnels',
                isDense: true,
              ),
            ),
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerLeft,
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final label in ['All', 'Client', 'Server', 'HTTP'])
                    FilterChip(
                      key: Key('tunnel-filter-${label.toLowerCase()}'),
                      label: Text(label),
                      selected: category == label,
                      onSelected: (_) => onCategory(label),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: ListView(
                key: const Key('tunnel-master-list'),
                children: [
                  if (controller.tunnels.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 12),
                      child: Text(
                        'No tunnels configured yet. Pick a preset or add a tunnel.',
                      ),
                    )
                  else if (noneMatch)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 12),
                      child: Text('No tunnels match this filter.'),
                    ),
                  if (showClients)
                    _Group(
                      title: 'CLIENT TUNNELS',
                      count: clients.length,
                      children: [
                        for (final tunnel in clients)
                          _TunnelRow(
                            controller: controller,
                            tunnel: tunnel,
                            selected: tunnel.name == selectedName,
                            onTap: () => onSelect(tunnel),
                          ),
                      ],
                    ),
                  if (showServers)
                    _Group(
                      title: 'SERVER TUNNELS & PROXIES',
                      count: servers.length,
                      children: [
                        for (final tunnel in servers)
                          _TunnelRow(
                            controller: controller,
                            tunnel: tunnel,
                            selected: tunnel.name == selectedName,
                            onTap: () => onSelect(tunnel),
                          ),
                      ],
                    ),
                  if (showHttp)
                    _Group(
                      key: const Key('tunnel-section-http'),
                      title: 'HTTP SERVERS',
                      count: https.length,
                      children: [
                        for (final tunnel in https)
                          _TunnelRow(
                            controller: controller,
                            tunnel: tunnel,
                            selected: tunnel.name == selectedName,
                            onTap: () => onSelect(tunnel),
                          ),
                      ],
                    ),
                  const SizedBox(height: 12),
                  Text(
                    'ONE-CLICK PRESETS',
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      letterSpacing: 0.6,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final preset in controller.tunnelPresets)
                        _PresetChip(
                          preset: preset,
                          state: presetState(preset),
                          onApply: () => onApplyPreset(preset),
                          onPrefill:
                              preset['tunnel'] is Map &&
                                  '${(preset['tunnel'] as Map)['name'] ?? ''}'
                                      .isNotEmpty
                              ? () => onPrefillPreset(preset)
                              : null,
                        ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    key: const Key('add-tunnel'),
                    onPressed: onAddTunnel,
                    icon: const Icon(Icons.add),
                    label: const Text('Add tunnel'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    key: const Key('add-http-server'),
                    onPressed: onAddHttp,
                    icon: const Icon(Icons.language),
                    label: const Text('Add HTTP server'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Group extends StatelessWidget {
  const _Group({
    super.key,
    required this.title,
    required this.count,
    required this.children,
  });
  final String title;
  final int count;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 8, 4, 6),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      letterSpacing: 0.6,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
                Text(
                  '$count',
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          ...children,
        ],
      ),
    );
  }
}

class _TunnelRow extends StatelessWidget {
  const _TunnelRow({
    required this.controller,
    required this.tunnel,
    required this.selected,
    required this.onTap,
  });
  final AppController controller;
  final TunnelEntry tunnel;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final b32 = controller.resolveTunnelB32(tunnel);
    final trailing = tunnel.type == 'http' && b32.isNotEmpty
        ? _shortB32(b32)
        : (tunnel.port.isEmpty ? '' : ':${tunnel.port}');
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Material(
        color: selected ? scheme.secondaryContainer : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          key: Key('tunnel-row-${tunnel.name}'),
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
            child: Row(
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: tunnel.enabled
                        ? const Color(0xFF3DDC97)
                        : scheme.outline,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 8),
                CircleAvatar(
                  radius: 14,
                  backgroundColor: scheme.surfaceContainerHighest,
                  child: Icon(_typeIcon(tunnel.type), size: 16),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tunnel.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      Text(
                        _subtitle(tunnel),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall
                            ?.copyWith(color: scheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
                if (trailing.isNotEmpty) ...[
                  const SizedBox(width: 8),
                  Text(
                    trailing,
                    style: Theme.of(context).textTheme.labelMedium,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PresetChip extends StatelessWidget {
  const _PresetChip({
    required this.preset,
    required this.state,
    required this.onApply,
    this.onPrefill,
  });
  final Map<String, dynamic> preset;
  final String state;
  final VoidCallback onApply;
  final VoidCallback? onPrefill;

  @override
  Widget build(BuildContext context) {
    final id = '${preset['id']}';
    return SizedBox(
      width: 168,
      child: Card(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${preset['name']}',
                key: Key('tunnel-preset-$id'),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.labelLarge,
              ),
              const SizedBox(height: 4),
              Text(
                state,
                key: Key('preset-state-$id'),
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 4,
                children: [
                  TextButton(
                    key: Key('apply-preset-$id'),
                    onPressed: onApply,
                    child: const Text('Apply'),
                  ),
                  if (onPrefill != null)
                    TextButton(
                      key: Key('prefill-preset-$id'),
                      onPressed: onPrefill,
                      child: const Text('Prefill'),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DetailPane extends StatelessWidget {
  const _DetailPane({
    required this.controller,
    required this.selected,
    required this.creating,
    required this.pendingEnabled,
    required this.name,
    required this.host,
    required this.port,
    required this.keys,
    required this.dest,
    required this.inHops,
    required this.outHops,
    required this.inQty,
    required this.outQty,
    required this.type,
    required this.onType,
    required this.onEnabled,
    required this.onApply,
    required this.onRefresh,
    required this.onDelete,
    required this.onCopy,
    required this.onOpen,
    required this.onDiscard,
    required this.onSave,
    required this.onAddTunnel,
    required this.onAddHttp,
  });

  final AppController controller;
  final TunnelEntry? selected;
  final bool creating;
  final bool pendingEnabled;
  final TextEditingController name;
  final TextEditingController host;
  final TextEditingController port;
  final TextEditingController keys;
  final TextEditingController dest;
  final TextEditingController inHops;
  final TextEditingController outHops;
  final TextEditingController inQty;
  final TextEditingController outQty;
  final String type;
  final ValueChanged<String> onType;
  final ValueChanged<bool> onEnabled;
  final VoidCallback onApply;
  final VoidCallback onRefresh;
  final VoidCallback onDelete;
  final Future<void> Function(String b32) onCopy;
  final Future<void> Function(String b32) onOpen;
  final VoidCallback onDiscard;
  final VoidCallback onSave;
  final VoidCallback onAddTunnel;
  final VoidCallback onAddHttp;

  @override
  Widget build(BuildContext context) {
    if (!creating && selected == null) {
      return Card(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'Select a tunnel, pick a preset, or add a new tunnel.',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  children: [
                    FilledButton(
                      onPressed: onAddTunnel,
                      child: const Text('Add tunnel'),
                    ),
                    OutlinedButton(
                      onPressed: onAddHttp,
                      child: const Text('Add HTTP server'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
    }

    final tunnel = selected;
    final b32 = tunnel == null ? '' : controller.resolveTunnelB32(tunnel);
    final canOpen =
        b32.isNotEmpty &&
        (tunnel?.type == 'http' ||
            (tunnel?.destination.toLowerCase().endsWith('.i2p') ?? false));
    final editorTitle = creating
        ? 'New tunnel'
        : 'Edit ${tunnel?.name ?? name.text}';

    return ListView(
      key: const Key('tunnel-detail-pane'),
      children: [
        if (tunnel != null) ...[
          Card(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
              child: Wrap(
                spacing: 10,
                runSpacing: 10,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  CircleAvatar(child: Icon(_typeIcon(tunnel.type))),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 280),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          tunnel.name,
                          style: Theme.of(context).textTheme.titleLarge,
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          _headerSubtitle(tunnel),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  Chip(label: Text(_typeBadge(tunnel.type))),
                  Chip(
                    key: Key('tunnel-state-${tunnel.name}'),
                    label: Text(tunnel.enabled ? 'Enabled' : 'Disabled'),
                  ),
                  Switch(
                    key: Key('tunnel-enabled-${tunnel.name}'),
                    value: pendingEnabled,
                    onChanged: onEnabled,
                  ),
                  FilledButton(
                    key: Key('apply-tunnel-${tunnel.name}'),
                    onPressed: onApply,
                    child: const Text('Apply'),
                  ),
                  IconButton(
                    key: const Key('tunnel-refresh'),
                    tooltip: 'Refresh',
                    onPressed: onRefresh,
                    icon: const Icon(Icons.refresh),
                  ),
                  IconButton(
                    key: const Key('tunnel-delete'),
                    tooltip: 'Delete',
                    onPressed: onDelete,
                    icon: const Icon(Icons.delete_outline),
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
                    'I2P ADDRESS (.B32.I2P)',
                    style: Theme.of(context).textTheme.labelSmall
                        ?.copyWith(letterSpacing: 0.6),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 520),
                        child: SelectableText(
                          b32.isEmpty ? 'Not generated yet' : b32,
                          key: const Key('tunnel-b32'),
                        ),
                      ),
                      OutlinedButton.icon(
                        key: const Key('copy-b32'),
                        onPressed: b32.isEmpty ? null : () => onCopy(b32),
                        icon: const Icon(Icons.copy, size: 16),
                        label: const Text('Copy'),
                      ),
                      OutlinedButton.icon(
                        key: const Key('open-b32'),
                        onPressed: canOpen ? () => onOpen(b32) : null,
                        icon: const Icon(Icons.open_in_browser, size: 16),
                        label: const Text('Open in Browser'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, constraints) {
              final stacked = constraints.maxWidth < 640;
              final endpoint = _SummaryCard(
                title: 'Endpoint',
                rows: [
                  (
                    'Local host',
                    _orDash(tunnel.host.isEmpty ? tunnel.address : tunnel.host),
                  ),
                  ('Local port', _orDash(tunnel.port)),
                  if (tunnel.address.isNotEmpty)
                    ('Bind address', tunnel.address),
                  ('Keys file', _orDash(tunnel.keys)),
                  ('Type', tunnel.type),
                  ('Destination', _orDash(tunnel.destination)),
                  if (tunnel.inport.isNotEmpty) ('In port', tunnel.inport),
                  if (tunnel.destinationPort.isNotEmpty)
                    ('Destination port', tunnel.destinationPort),
                ],
              );
              final hops = _SummaryCard(
                title: 'Hops & tunnel settings',
                rows: [
                  ('Inbound hops', _orDash(tunnel.inboundLength)),
                  ('Outbound hops', _orDash(tunnel.outboundLength)),
                  ('Inbound quantity', _orDash(tunnel.inboundQuantity)),
                  ('Outbound quantity', _orDash(tunnel.outboundQuantity)),
                  if (tunnel.signatureType.isNotEmpty)
                    ('Signature type', tunnel.signatureType),
                  if (tunnel.accessList.isNotEmpty)
                    ('Access list', tunnel.accessList),
                ],
              );
              if (stacked) {
                return Column(
                  children: [endpoint, const SizedBox(height: 12), hops],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: endpoint),
                  const SizedBox(width: 12),
                  Expanded(child: hops),
                ],
              );
            },
          ),
          const SizedBox(height: 12),
        ],
        Card(
          key: const Key('tunnel-editor'),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.edit_outlined, size: 18),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        editorTitle,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                    Text(
                      'Inline editor · no popup dialog',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                _twoCol(
                  context,
                  TextField(
                    key: const Key('tunnel-field-name'),
                    controller: name,
                    decoration: const InputDecoration(labelText: 'Name'),
                  ),
                  DropdownButtonFormField<String>(
                    key: const Key('tunnel-field-type'),
                    // ignore: deprecated_member_use
                    value: type,
                    decoration: const InputDecoration(labelText: 'Type'),
                    items: [
                      for (final item in _tunnelTypes)
                        DropdownMenuItem(value: item, child: Text(item)),
                    ],
                    onChanged: (value) => onType(value ?? 'client'),
                  ),
                ),
                const SizedBox(height: 8),
                _twoCol(
                  context,
                  TextField(
                    key: const Key('tunnel-field-host'),
                    controller: host,
                    decoration: const InputDecoration(labelText: 'Host'),
                  ),
                  TextField(
                    key: const Key('tunnel-field-port'),
                    controller: port,
                    decoration: const InputDecoration(labelText: 'Port'),
                  ),
                ),
                const SizedBox(height: 8),
                _twoCol(
                  context,
                  TextField(
                    key: const Key('tunnel-field-keys'),
                    controller: keys,
                    decoration: const InputDecoration(labelText: 'Keys file'),
                  ),
                  TextField(
                    key: const Key('tunnel-field-dest'),
                    controller: dest,
                    decoration: const InputDecoration(
                      labelText: 'Destination (optional, .i2p / b32)',
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                LayoutBuilder(
                  builder: (context, constraints) {
                    final fields = [
                      TextField(
                        key: const Key('tunnel-field-in-hops'),
                        controller: inHops,
                        decoration: const InputDecoration(labelText: 'In hops'),
                      ),
                      TextField(
                        key: const Key('tunnel-field-out-hops'),
                        controller: outHops,
                        decoration: const InputDecoration(
                          labelText: 'Out hops',
                        ),
                      ),
                      TextField(
                        key: const Key('tunnel-field-in-qty'),
                        controller: inQty,
                        decoration: const InputDecoration(
                          labelText: 'In quantity',
                        ),
                      ),
                      TextField(
                        key: const Key('tunnel-field-out-qty'),
                        controller: outQty,
                        decoration: const InputDecoration(
                          labelText: 'Out quantity',
                        ),
                      ),
                    ];
                    if (constraints.maxWidth < 640) {
                      return Column(
                        children: [
                          for (final field in fields) ...[
                            field,
                            const SizedBox(height: 8),
                          ],
                        ],
                      );
                    }
                    return Row(
                      children: [
                        for (var i = 0; i < fields.length; i++) ...[
                          if (i > 0) const SizedBox(width: 8),
                          Expanded(child: fields[i]),
                        ],
                      ],
                    );
                  },
                ),
                const SizedBox(height: 12),
                Align(
                  alignment: Alignment.centerRight,
                  child: Wrap(
                    spacing: 8,
                    children: [
                      OutlinedButton(
                        key: const Key('tunnel-discard'),
                        onPressed: onDiscard,
                        child: const Text('Discard'),
                      ),
                      FilledButton.icon(
                        key: const Key('tunnel-save'),
                        onPressed: onSave,
                        icon: const Icon(Icons.save_outlined),
                        label: const Text('Save changes'),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _twoCol(BuildContext context, Widget left, Widget right) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 560) {
          return Column(children: [left, const SizedBox(height: 8), right]);
        }
        return Row(
          children: [
            Expanded(child: left),
            const SizedBox(width: 8),
            Expanded(child: right),
          ],
        );
      },
    );
  }
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({required this.title, required this.rows});
  final String title;
  final List<(String, String)> rows;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 8),
            for (final row in rows)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        row.$1,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        row.$2,
                        textAlign: TextAlign.right,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

IconData _typeIcon(String type) {
  switch (type) {
    case 'http':
      return Icons.language;
    case 'socks':
    case 'httpproxy':
      return Icons.alt_route;
    case 'server':
    case 'udpserver':
      return Icons.dns_outlined;
    case 'irc':
      return Icons.forum_outlined;
    default:
      return Icons.south_west;
  }
}

String _typeBadge(String type) {
  switch (type) {
    case 'http':
      return 'HTTP server';
    default:
      return type;
  }
}

String _subtitle(TunnelEntry tunnel) {
  final target = tunnel.destination.isNotEmpty
      ? tunnel.destination
      : (tunnel.keys.isNotEmpty
            ? tunnel.keys
            : [
                if (tunnel.host.isNotEmpty) tunnel.host,
                if (tunnel.port.isNotEmpty) tunnel.port,
              ].join(':'));
  return [tunnel.type, if (target.isNotEmpty) target].join(' · ');
}

String _headerSubtitle(TunnelEntry tunnel) {
  final localHost = tunnel.host.isEmpty ? tunnel.address : tunnel.host;
  final local = [
    if (localHost.isNotEmpty) localHost,
    if (tunnel.port.isNotEmpty) tunnel.port,
  ].join(':');
  return [
    if (tunnel.type == 'http' && local.isNotEmpty)
      'Publishes the local site on $local to I2P',
    if (tunnel.type != 'http' && tunnel.destination.isNotEmpty)
      tunnel.destination,
    if (tunnel.keys.isNotEmpty) 'keys ${tunnel.keys}',
  ].join(' · ');
}

String _shortB32(String b32) {
  if (b32.length <= 16) return b32;
  return '${b32.substring(0, 4)}…${b32.substring(b32.length - 8)}';
}

String _orDash(String value) => value.trim().isEmpty ? '—' : value;
