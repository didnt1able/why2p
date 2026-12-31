import 'dart:async';

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'app_controller.dart';
import 'app_nav.dart';
import 'contrast.dart';
import 'log_parse.dart';
import 'widgets.dart';

class LogsPage extends StatefulWidget {
  const LogsPage({super.key, required this.controller});
  final AppController controller;
  @override
  State<LogsPage> createState() => _LogsPageState();
}

class _LogsPageState extends State<LogsPage> {
  static const _pauseThreshold = 32.0;

  final query = TextEditingController();
  final scroll = ScrollController();
  String get level => widget.controller.logsLevel;
  set level(String value) => widget.controller.logsLevel = value;
  String get component => widget.controller.logsComponent;
  set component(String value) => widget.controller.logsComponent = value;
  bool get following => widget.controller.logsFollowing;
  set following(bool value) => widget.controller.logsFollowing = value;
  bool autoScroll = true;
  bool get wrapLines => widget.controller.logsWrapLines;
  set wrapLines(bool value) => widget.controller.logsWrapLines = value;
  bool _programmaticScroll = false;
  bool _userScroll = false;
  Timer? _timer;
  DateTime? _updatedAt;
  String _lastLogs = '';
  List<ParsedLogLine> _parsedCache = const [];
  String _parsedKey = '';

  @override
  void initState() {
    super.initState();
    query.text = widget.controller.logsQuery;
    query.addListener(() {
      widget.controller.logsQuery = query.text;
    });
    _lastLogs = _logText();
    widget.controller.addListener(_onLogs);
    widget.controller.setLogsLive(true);
    _timer = Timer.periodic(const Duration(milliseconds: 1500), (_) {
      if (!following) return;
      widget.controller.refreshLogs(
        level: level == 'all' ? '' : level,
        q: query.text,
      );
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      widget.controller.refreshLogs();
      _jumpToBottom();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    widget.controller.setLogsLive(false);
    widget.controller.removeListener(_onLogs);
    query.dispose();
    scroll.dispose();
    super.dispose();
  }

  String _logText() =>
      widget.controller.logs.map((line) => line.raw).join('\n');

  void _onLogs() {
    final next = _logText();
    if (next == _lastLogs || !mounted) return;
    _lastLogs = next;
    _updatedAt = DateTime.now();
    setState(() {});
    if (autoScroll && following) {
      _jumpToBottom();
    }
  }

  void _jumpToBottom({int remaining = 4}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !scroll.hasClients || !following || !autoScroll) return;
      _programmaticScroll = true;
      final target = scroll.position.maxScrollExtent;
      if ((scroll.position.pixels - target).abs() > 0.5) {
        scroll.jumpTo(target);
      }
      _programmaticScroll = false;
      if (remaining > 0) {
        _jumpToBottom(remaining: remaining - 1);
      }
    });
  }

  bool _onScrollNotification(ScrollNotification notification) {
    if (_programmaticScroll) return false;
    if (notification.metrics.axis != Axis.vertical) return false;
    if (notification is UserScrollNotification) {
      _userScroll = notification.direction != ScrollDirection.idle;
    }
    final dragged =
        notification is ScrollUpdateNotification &&
        notification.dragDetails != null;
    final userUpdate = notification is ScrollUpdateNotification && _userScroll;
    final userEnded =
        notification is ScrollEndNotification &&
        (notification.dragDetails != null || _userScroll);
    if (dragged || userUpdate || userEnded) {
      _pauseIfScrolledAway();
    }
    if (notification is UserScrollNotification &&
        notification.direction == ScrollDirection.idle) {
      _userScroll = false;
    }
    return false;
  }

  bool _onScrollMetrics(ScrollMetricsNotification notification) {
    if (_programmaticScroll) return false;
    if (notification.metrics.axis != Axis.vertical) return false;
    if (following &&
        autoScroll &&
        notification.metrics.maxScrollExtent - notification.metrics.pixels >
            0.5) {
      _jumpToBottom();
    }
    return false;
  }

  void _pauseIfScrolledAway() {
    if (!following || !scroll.hasClients) return;
    final position = scroll.position;
    if (position.maxScrollExtent - position.pixels > _pauseThreshold) {
      _pauseLive();
    }
  }

  void _pauseLive() {
    if (!following && !autoScroll) return;
    setState(() {
      following = false;
      autoScroll = false;
    });
    widget.controller.setLogsLive(false);
  }

  void _resumeLive() {
    setState(() {
      following = true;
      autoScroll = true;
    });
    widget.controller.setLogsLive(true);
    _jumpToBottom();
  }

  List<ParsedLogLine> get _parsed {
    final logs = widget.controller.logs;
    final key = '${logs.length}|${logs.isEmpty ? '' : logs.first.raw}|${logs.isEmpty ? '' : logs.last.raw}|$_lastLogs';
    if (key == _parsedKey) return _parsedCache;
    _parsedKey = key;
    _parsedCache = [
      for (final line in logs) parseLogLine(line.raw, fallbackLevel: line.level),
    ];
    return _parsedCache;
  }

  List<ParsedLogLine> get _visible {
    final q = query.text.trim().toLowerCase();
    return [
      for (final line in _parsed)
        if ((level == 'all' || line.level == level) &&
            (component == 'all' ||
                line.component.toLowerCase() == component.toLowerCase()) &&
            (q.isEmpty ||
                line.raw.toLowerCase().contains(q) ||
                line.message.toLowerCase().contains(q)))
          line,
    ];
  }

  int _count(String want) =>
      _parsed.where((line) => want == 'all' || line.level == want).length;

  int get _matchCount {
    final q = query.text.trim().toLowerCase();
    if (q.isEmpty) return 0;
    return _visible
        .where(
          (line) =>
              line.raw.toLowerCase().contains(q) ||
              line.message.toLowerCase().contains(q),
        )
        .length;
  }

  Future<void> _copyVisible() async {
    final text = _visible.map((line) => line.raw).join('\n');
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('Logs copied')));
  }

  Future<void> _export() async {
    var text = _logText();
    final api = widget.controller.api;
    if (api != null) {
      try {
        final exported = await api.exportLogs();
        if (exported.trim().isNotEmpty) text = exported;
      } catch (_) {}
    }
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('Logs exported')));
  }

  @override
  Widget build(BuildContext context) {
    final visible = _visible;
    final components = {'all', for (final line in _parsed) line.component};
    final alerts = [
      for (final line in _parsed)
        if (line.level == 'warn' || line.level == 'error') line,
    ];
    final grouped = <String, List<ParsedLogLine>>{};
    for (final line in alerts) {
      grouped.putIfAbsent('${line.level}|${line.message}', () => []).add(line);
    }
    final updated = _updatedAt == null
        ? 'updated just now'
        : 'updated ${_ago(_updatedAt!)}';
    return PageFrame(
      title: 'Logs',
      subtitle: 'Live i2pd log with level filters, search and one-click copy.',
      actions: [
        StatusPill(
          key: const Key('logs-following-pill'),
          label: following ? 'Following · $updated' : 'Paused',
          ok: following,
        ),
        OutlinedButton.icon(
          key: const Key('logs-pause'),
          onPressed: following ? _pauseLive : _resumeLive,
          icon: Icon(following ? Icons.pause : Icons.play_arrow, size: 18),
          label: Text(following ? 'Pause' : 'Resume live logs'),
        ),
        OutlinedButton.icon(
          key: const Key('log-export'),
          onPressed: _copyVisible,
          icon: const Icon(Icons.copy, size: 18),
          label: const Text('Copy visible'),
        ),
        OutlinedButton.icon(
          key: const Key('logs-export-file'),
          onPressed: _export,
          icon: const Icon(Icons.download, size: 18),
          label: const Text('Export…'),
        ),
        TextButton.icon(
          onPressed: () => widget.controller.clearLogBuffer(),
          icon: Icon(
            Icons.delete_outline,
            size: 18,
            color: Theme.of(context).colorScheme.error,
          ),
          label: Text(
            'Clear',
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ),
        OutlinedButton(
          onPressed: () => AppNav.go(context, 'router'),
          child: const Text('Raw config'),
        ),
      ],
      child: LayoutBuilder(
        builder: (context, constraints) {
          final stacked = constraints.maxWidth < 820;
          final main = _console(visible, components);
          final rail = _rail(alerts, grouped);
          if (stacked) {
            const railHeight = 168.0;
            const minMain = 360.0;
            if (constraints.maxHeight < minMain + railHeight + 12) {
              return ListView(
                children: [
                  SizedBox(height: minMain, child: main),
                  const SizedBox(height: 12),
                  SizedBox(height: railHeight, child: rail),
                ],
              );
            }
            return Column(
              children: [
                Expanded(child: main),
                const SizedBox(height: 12),
                SizedBox(height: railHeight, child: rail),
              ],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: main),
              const SizedBox(width: 12),
              SizedBox(width: 300, child: rail),
            ],
          );
        },
      ),
    );
  }

  Widget _console(List<ParsedLogLine> visible, Set<String> components) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const Key('logs-search'),
                    controller: query,
                    decoration: InputDecoration(
                      prefixIcon: const Icon(Icons.search),
                      hintText: 'Search logs',
                      isDense: true,
                      suffixText: query.text.trim().isEmpty
                          ? null
                          : '$_matchCount matches',
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                for (final chip in [
                  ('all', 'All  ${_count('all')}'),
                  ('debug', 'Debug  ${_count('debug')}'),
                  ('info', 'Info  ${_count('info')}'),
                  ('warn', 'Warn  ${_count('warn')}'),
                  ('error', 'Error  ${_count('error')}'),
                ])
                  FilterChip(
                    key: Key('logs-level-${chip.$1}'),
                    label: Text(chip.$2),
                    selected: level == chip.$1,
                    onSelected: (_) => setState(() => level = chip.$1),
                  ),
                DropdownButton<String>(
                  key: const Key('logs-component'),
                  value: components.contains(component) ? component : 'all',
                  items: [
                    for (final item in components)
                      DropdownMenuItem(
                        value: item,
                        child: Text(item == 'all' ? 'Component' : item),
                      ),
                  ],
                  onChanged: (v) => setState(() => component = v ?? 'all'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            _tableHeader(),
            const Divider(height: 1),
            Expanded(
              child: Stack(
                children: [
                  SelectionArea(
                    key: const Key('log-selection'),
                    child: visible.isEmpty
                        ? const Center(
                            child: Text('No log lines match these filters.'),
                          )
                        : NotificationListener<ScrollMetricsNotification>(
                            onNotification: _onScrollMetrics,
                            child: NotificationListener<ScrollNotification>(
                              onNotification: _onScrollNotification,
                              child: ListView.builder(
                                key: const Key('logs-list'),
                                controller: scroll,
                                itemCount: visible.length,
                                itemBuilder: (context, i) =>
                                    _logRow(visible[i]),
                              ),
                            ),
                          ),
                  ),
                  if (!following)
                    Positioned(
                      left: 12,
                      right: 12,
                      bottom: 12,
                      child: Align(
                        alignment: Alignment.bottomCenter,
                        child: _resumeLiveButton(),
                      ),
                    ),
                ],
              ),
            ),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    '${visible.length} of ${widget.controller.logs.length} lines shown',
                  ),
                  if (query.text.trim().isNotEmpty)
                    Text(
                      'Highlighting "${query.text.trim()}" · $_matchCount matches',
                    ),
                  FilterChip(
                    key: const Key('logs-autoscroll'),
                    label: const Text('Auto-scroll'),
                    selected: autoScroll,
                    onSelected: (v) {
                      if (v) {
                        _resumeLive();
                      } else {
                        _pauseLive();
                      }
                    },
                  ),
                  FilterChip(
                    key: const Key('logs-wrap'),
                    label: const Text('Wrap lines'),
                    selected: wrapLines,
                    onSelected: (v) => setState(() => wrapLines = v),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _resumeLiveButton() {
    final scheme = Theme.of(context).colorScheme;
    return FilledButton.icon(
      key: const Key('logs-resume-live'),
      onPressed: _resumeLive,
      style: FilledButton.styleFrom(
        backgroundColor: scheme.primary,
        foregroundColor: scheme.onPrimary,
        disabledBackgroundColor: scheme.primary,
        disabledForegroundColor: scheme.onPrimary,
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        elevation: 3,
        shadowColor: scheme.shadow.withValues(alpha: 0.45),
        shape: const StadiumBorder(),
      ),
      icon: const Icon(Icons.play_arrow, size: 18),
      label: const Text('Resume live logs'),
    );
  }

  Widget _tableHeader() {
    final style = Theme.of(context).textTheme.labelSmall;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          SizedBox(width: 78, child: Text('TIME', style: style)),
          SizedBox(width: 72, child: Text('LEVEL', style: style)),
          SizedBox(width: 110, child: Text('COMPONENT', style: style)),
          Expanded(child: Text('MESSAGE', style: style)),
        ],
      ),
    );
  }

  Widget _logRow(ParsedLogLine line) {
    final scheme = Theme.of(context).colorScheme;
    final bg = switch (line.level) {
      'error' => scheme.errorContainer.withValues(alpha: 0.45),
      'warn' => ContrastPalette.warningFill(context),
      _ => Colors.transparent,
    };
    final q = query.text.trim();
    final rowFg = line.level == 'warn'
        ? ContrastPalette.warningForeground(context)
        : scheme.onSurface;
    return Container(
      key: line.level == 'warn'
          ? const Key('log-warn-row')
          : (line.level == 'error' ? const Key('log-error-row') : null),
      color: bg,
      padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 78,
            child: Text(
              line.time.isEmpty ? '—' : line.time,
              style: TextStyle(
                fontFamily: 'monospace',
                fontSize: 12,
                color: rowFg,
              ),
            ),
          ),
          SizedBox(width: 72, child: _levelChip(line.level)),
          SizedBox(
            width: 110,
            child: Text(
              line.component,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: 'monospace',
                fontSize: 12,
                color: rowFg,
              ),
            ),
          ),
          Expanded(
            child: wrapLines
                ? _highlighted(line.message, q, rowFg)
                : SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: _highlighted(line.message, q, rowFg),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _levelChip(String level) {
    final colors = ContrastPalette.logLevel(context, level);
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        key: Key('log-level-chip-$level'),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          color: colors.bg,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Text(
          logLevelLabel(level),
          style: TextStyle(
            color: colors.fg,
            fontSize: 11,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }

  Widget _highlighted(String text, String query, Color foreground) {
    final style = TextStyle(
      fontFamily: 'monospace',
      fontSize: 12,
      color: foreground,
    );
    if (query.isEmpty) {
      return Text(text, style: style, maxLines: wrapLines ? null : 1);
    }
    final lower = text.toLowerCase();
    final needle = query.toLowerCase();
    final spans = <TextSpan>[];
    var start = 0;
    while (true) {
      final index = lower.indexOf(needle, start);
      if (index < 0) {
        spans.add(TextSpan(text: text.substring(start)));
        break;
      }
      if (index > start) {
        spans.add(TextSpan(text: text.substring(start, index)));
      }
      spans.add(
        TextSpan(
          text: text.substring(index, index + needle.length),
          style: const TextStyle(
            backgroundColor: ContrastPalette.searchHighlight,
            color: ContrastPalette.searchHighlightFg,
            fontWeight: FontWeight.w700,
          ),
        ),
      );
      start = index + needle.length;
    }
    return Text.rich(TextSpan(style: style, children: spans));
  }

  Widget _rail(
    List<ParsedLogLine> alerts,
    Map<String, List<ParsedLogLine>> grouped,
  ) {
    return ListView(
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Recent warnings & errors',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                if (grouped.isEmpty)
                  const Text('No warnings or errors in the current buffer.'),
                for (final entry in grouped.entries.take(6))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            _levelChip(entry.value.first.level),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                entry.value.first.message,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            if (entry.value.length > 1)
                              Text('×${entry.value.length}'),
                          ],
                        ),
                        Text(
                          'Last ${entry.value.last.time.isEmpty ? '—' : entry.value.last.time}',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                if (alerts.any(
                  (e) => e.message.toLowerCase().contains('address'),
                ))
                  OutlinedButton(
                    onPressed: () => AppNav.go(context, 'addressbook'),
                    child: const Text('Open Addressbook →'),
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
                  'Log settings',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                Text('Log level  ${widget.controller.status.config.loglevel}'),
                const Text('Log file  i2pd.log'),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  children: [
                    if (!(widget.controller.webMode))
                      OutlinedButton(
                        onPressed: () =>
                            widget.controller.run((api) => api.openDir('logs')),
                        child: const Text('Open log folder'),
                      ),
                    TextButton(
                      onPressed: () => AppNav.go(context, 'router'),
                      child: const Text('Raw config'),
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

  String _ago(DateTime time) {
    final seconds = DateTime.now().difference(time).inSeconds;
    if (seconds < 5) return 'just now';
    if (seconds < 60) return '${seconds}s ago';
    return '${seconds ~/ 60}m ago';
  }
}
