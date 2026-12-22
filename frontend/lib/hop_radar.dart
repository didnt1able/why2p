import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'contrast.dart';
import 'models.dart';

class TunnelVisualizer extends StatefulWidget {
  const TunnelVisualizer({
    super.key,
    required this.tunnels,
    this.history = const [],
    this.inboundBps = 0,
    this.outboundBps = 0,
    this.successRate = 0,
  });

  final List<LiveTunnel> tunnels;
  final List<BandwidthSample> history;
  final double inboundBps;
  final double outboundBps;
  final int successRate;

  @override
  State<TunnelVisualizer> createState() => _TunnelVisualizerState();
}

class _TunnelVisualizerState extends State<TunnelVisualizer> {
  String? filter;

  void _toggle(String direction) {
    setState(() => filter = filter == direction ? null : direction);
  }

  @override
  Widget build(BuildContext context) {
    final inbound = _count('inbound');
    final outbound = _count('outbound');
    final transit = _count('transit');
    final total = widget.tunnels.length;
    final samples = _lastMinute(widget.history);
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Tunnel activity', style: theme.textTheme.titleMedium),
            const SizedBox(height: 12),
            LayoutBuilder(
              builder: (context, constraints) {
                final gauges = _gauges(inbound, outbound, transit, total);
                final side = _side(samples);
                if (constraints.maxWidth < 860) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      gauges,
                      const SizedBox(height: 16),
                      side,
                      if (filter != null) ...[
                        const SizedBox(height: 10),
                        _filterStrip(),
                      ],
                    ],
                  );
                }
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: gauges),
                        const SizedBox(width: 16),
                        Expanded(child: side),
                      ],
                    ),
                    if (filter != null) ...[
                      const SizedBox(height: 10),
                      _filterStrip(),
                    ],
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  int _count(String direction) =>
      widget.tunnels.where((tunnel) => tunnel.direction == direction).length;

  Widget _gauges(int inbound, int outbound, int transit, int total) {
    final denom = total == 0 ? 1 : total;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = _HudColors.of(scheme);
    return Column(
      key: const Key('tunnel-hud'),
      children: [
        SizedBox(
          height: 260,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final size = Size(constraints.maxWidth, constraints.maxHeight);
              return GestureDetector(
                key: const Key('hud-gauges'),
                behavior: HitTestBehavior.opaque,
                onTapDown: (details) {
                  final hit = _ringAt(details.localPosition, size);
                  if (hit != null) _toggle(hit);
                },
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    RepaintBoundary(
                      child: _AnimatedArcs(
                        inbound: inbound / denom,
                        outbound: outbound / denom,
                        transit: transit / denom,
                        selected: filter,
                        colors: colors,
                      ),
                    ),
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '$total',
                          key: const Key('hud-active-count'),
                          style: theme.textTheme.headlineMedium?.copyWith(
                            color: scheme.onSurface,
                            fontWeight: FontWeight.w700,
                            height: 1,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'ACTIVE TUNNELS',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                            letterSpacing: 1.1,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          _successLabel(),
                          key: const Key('hud-success'),
                          style: theme.textTheme.labelLarge?.copyWith(
                            color: scheme.primary,
                            fontFamily: 'monospace',
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          alignment: WrapAlignment.center,
          children: [
            _pill('inbound', 'Inbound', inbound, colors.inbound),
            _pill('outbound', 'Outbound', outbound, colors.outbound),
            _pill('transit', 'Transit', transit, colors.transit),
          ],
        ),
      ],
    );
  }

  Widget _pill(String direction, String label, int count, Color color) {
    final on = filter == direction;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return InkWell(
      key: Key('lane-$direction'),
      borderRadius: BorderRadius.circular(999),
      onTap: () => _toggle(direction),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: on
              ? color.withValues(alpha: 0.16)
              : scheme.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: on ? color : scheme.outlineVariant,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
            const SizedBox(width: 6),
            Text(
              '$label $count',
              style: theme.textTheme.labelLarge?.copyWith(
                color: scheme.onSurface,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _filterStrip() {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final matches = widget.tunnels
        .where((tunnel) => tunnel.direction == filter)
        .toList();
    return Container(
      key: const Key('hud-filter-list'),
      constraints: const BoxConstraints(maxHeight: 148),
      decoration: _panel(scheme, scheme.surfaceContainer),
      child: matches.isEmpty
          ? Padding(
              padding: const EdgeInsets.all(12),
              child: Text(
                'No tunnels in this direction',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            )
          : ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.symmetric(vertical: 6),
              children: [
                for (final tunnel in matches)
                  Padding(
                    key: Key('route-${tunnel.id}'),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 52,
                          child: Text(
                            tunnel.id,
                            style: theme.textTheme.labelLarge?.copyWith(
                              color: scheme.onSurface,
                              fontFamily: 'monospace',
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        _badge(tunnel.state),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            '${tunnel.hops.length} hops  ·  ${tunnel.bytes.isEmpty ? 'no byte count' : tunnel.bytes}',
                            key: Key('route-detail-${tunnel.id}'),
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
    );
  }

  Widget _badge(String state) {
    final theme = Theme.of(context);
    final colors = _HudColors.of(theme.colorScheme);
    final color = switch (state.toLowerCase()) {
      'building' => colors.building,
      'expiring' => colors.expiring,
      'failed' => colors.failed,
      _ => colors.established,
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        state.isEmpty ? 'established' : state,
        style: theme.textTheme.labelSmall?.copyWith(
          color: color,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  Widget _side(List<BandwidthSample> samples) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = _HudColors.of(scheme);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(12),
          decoration: _panel(scheme, scheme.surfaceContainer),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'THROUGHPUT (LAST 60s)',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                        letterSpacing: 0.8,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Text(
                    'IN ${formatRate(widget.inboundBps)}',
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: colors.inbound,
                      fontFamily: 'monospace',
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    'OUT ${formatRate(widget.outboundBps)}',
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: colors.outbound,
                      fontFamily: 'monospace',
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              RepaintBoundary(
                child: SizedBox(
                  key: const Key('hud-sparkline'),
                  height: 92,
                  width: double.infinity,
                  child: CustomPaint(
                    painter: _SparkPainter(
                      inbound: [for (final sample in samples) sample.inboundBps],
                      outbound: [
                        for (final sample in samples) sample.outboundBps,
                      ],
                      inboundColor: colors.inbound,
                      outboundColor: colors.outbound,
                      grid: scheme.outlineVariant,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            _health(
              keyName: 'pool-established',
              label: 'ESTABLISHED',
              count: _stateCount('established'),
              subtitle: 'Healthy tunnel pools',
              color: colors.established,
            ),
            const SizedBox(width: 8),
            _health(
              keyName: 'pool-building',
              label: 'BUILDING',
              count: _stateCount('building'),
              subtitle: 'Negotiating hops',
              color: colors.building,
            ),
            const SizedBox(width: 8),
            _health(
              keyName: 'pool-expiring',
              label: 'EXPIRING',
              count: _stateCount('expiring'),
              subtitle: 'Rotating < 2m',
              color: colors.expiring,
            ),
          ],
        ),
        const SizedBox(height: 10),
        Container(
          key: const Key('hud-status'),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: _panel(scheme, scheme.surfaceContainerHigh),
          child: Text(
            _statusLine(),
            style: theme.textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );
  }

  Widget _health({
    required String keyName,
    required String label,
    required int count,
    required String subtitle,
    required Color color,
  }) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Expanded(
      child: Container(
        key: Key(keyName),
        padding: const EdgeInsets.all(10),
        decoration: _panel(scheme, scheme.surfaceContainerHigh),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: theme.textTheme.labelSmall?.copyWith(
                color: color,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.6,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '$count',
              style: theme.textTheme.headlineSmall?.copyWith(
                color: scheme.onSurface,
                fontWeight: FontWeight.w700,
              ),
            ),
            Text(
              subtitle,
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }

  BoxDecoration _panel(ColorScheme scheme, Color fill) {
    return BoxDecoration(
      color: fill,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: scheme.outlineVariant),
    );
  }

  int _stateCount(String state) => widget.tunnels
      .where((tunnel) => tunnel.state.toLowerCase() == state)
      .length;

  String _successLabel() {
    if (widget.successRate > 0) return '${widget.successRate}% success';
    if (widget.tunnels.isEmpty) return '—';
    final ok = widget.tunnels.where((tunnel) {
      final state = tunnel.state.toLowerCase();
      return state != 'building' && state != 'failed';
    }).length;
    return '${((ok / widget.tunnels.length) * 100).round()}% success';
  }

  String _statusLine() {
    if (filter != null) {
      final n = _count(filter!);
      return 'Showing $filter  ·  $n tunnel${n == 1 ? '' : 's'}';
    }
    final top = _topTunnel();
    final share = _transitShare();
    final topText = top == null
        ? 'No active tunnel'
        : 'Top ${top.id}  ·  ${top.bytes.isEmpty ? top.state : top.bytes}';
    return '$topText    Transit share $share    Click a ring to filter';
  }

  LiveTunnel? _topTunnel() {
    LiveTunnel? best;
    var bestBytes = -1.0;
    for (final tunnel in widget.tunnels) {
      final bytes = _parseBytes(tunnel.bytes);
      if (bytes > bestBytes) {
        bestBytes = bytes;
        best = tunnel;
      }
    }
    return best;
  }

  String _transitShare() {
    var total = 0.0;
    var transit = 0.0;
    for (final tunnel in widget.tunnels) {
      final bytes = _parseBytes(tunnel.bytes);
      total += bytes;
      if (tunnel.direction == 'transit') transit += bytes;
    }
    if (total <= 0) return '—';
    return '${((transit / total) * 100).round()}%';
  }

  String? _ringAt(Offset local, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final dist = (local - center).distance;
    final outer = math.min(size.width, size.height) / 2 - 10;
    const bands = [
      ('inbound', 0.0),
      ('outbound', 22.0),
      ('transit', 44.0),
    ];
    for (final band in bands) {
      if ((dist - (outer - band.$2)).abs() <= 12) return band.$1;
    }
    return null;
  }
}

class _HudColors {
  const _HudColors({
    required this.inbound,
    required this.outbound,
    required this.transit,
    required this.established,
    required this.building,
    required this.expiring,
    required this.failed,
    required this.track,
  });

  factory _HudColors.of(ColorScheme scheme) {
    return _HudColors(
      inbound: scheme.primary,
      outbound: scheme.tertiary,
      transit: scheme.secondary,
      established: scheme.primary,
      building: scheme.secondary,
      expiring: scheme.tertiary,
      failed: scheme.error,
      track: ContrastPalette.hopTrack(scheme),
    );
  }

  final Color inbound;
  final Color outbound;
  final Color transit;
  final Color established;
  final Color building;
  final Color expiring;
  final Color failed;
  final Color track;
}

class _AnimatedArcs extends StatelessWidget {
  const _AnimatedArcs({
    required this.inbound,
    required this.outbound,
    required this.transit,
    required this.selected,
    required this.colors,
  });

  final double inbound;
  final double outbound;
  final double transit;
  final String? selected;
  final _HudColors colors;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(end: inbound),
      duration: const Duration(milliseconds: 360),
      curve: Curves.easeOutCubic,
      builder: (context, inValue, _) {
        return TweenAnimationBuilder<double>(
          tween: Tween<double>(end: outbound),
          duration: const Duration(milliseconds: 360),
          curve: Curves.easeOutCubic,
          builder: (context, outValue, _) {
            return TweenAnimationBuilder<double>(
              tween: Tween<double>(end: transit),
              duration: const Duration(milliseconds: 360),
              curve: Curves.easeOutCubic,
              builder: (context, transitValue, _) {
                return CustomPaint(
                  size: Size.infinite,
                  painter: _ArcPainter(
                    inbound: inValue,
                    outbound: outValue,
                    transit: transitValue,
                    selected: selected,
                    colors: colors,
                  ),
                );
              },
            );
          },
        );
      },
    );
  }
}

class _ArcPainter extends CustomPainter {
  _ArcPainter({
    required this.inbound,
    required this.outbound,
    required this.transit,
    required this.selected,
    required this.colors,
  });

  final double inbound;
  final double outbound;
  final double transit;
  final String? selected;
  final _HudColors colors;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final outer = math.min(size.width, size.height) / 2 - 10;
    _ring(canvas, center, outer, inbound, colors.inbound, 'inbound');
    _ring(canvas, center, outer - 22, outbound, colors.outbound, 'outbound');
    _ring(canvas, center, outer - 44, transit, colors.transit, 'transit');
  }

  void _ring(
    Canvas canvas,
    Offset center,
    double radius,
    double ratio,
    Color color,
    String direction,
  ) {
    final rect = Rect.fromCircle(center: center, radius: radius);
    final lit = selected == null || selected == direction;
    final track = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 13
      ..strokeCap = StrokeCap.round
      ..color = colors.track;
    canvas.drawArc(rect, 0, math.pi * 2, false, track);
    final sweep = (math.pi * 2 * ratio).clamp(0.0, math.pi * 2);
    if (sweep <= 0) return;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 13
      ..strokeCap = StrokeCap.round
      ..color = color.withValues(alpha: lit ? 1 : 0.32);
    canvas.drawArc(rect, -math.pi / 2, sweep, false, paint);
  }

  @override
  bool shouldRepaint(covariant _ArcPainter oldDelegate) {
    return oldDelegate.inbound != inbound ||
        oldDelegate.outbound != outbound ||
        oldDelegate.transit != transit ||
        oldDelegate.selected != selected ||
        oldDelegate.colors.inbound != colors.inbound ||
        oldDelegate.colors.outbound != colors.outbound ||
        oldDelegate.colors.transit != colors.transit ||
        oldDelegate.colors.track != colors.track;
  }
}

class _SparkPainter extends CustomPainter {
  _SparkPainter({
    required this.inbound,
    required this.outbound,
    required this.inboundColor,
    required this.outboundColor,
    required this.grid,
  });

  final List<double> inbound;
  final List<double> outbound;
  final Color inboundColor;
  final Color outboundColor;
  final Color grid;

  @override
  void paint(Canvas canvas, Size size) {
    final gridPaint = Paint()
      ..color = grid
      ..strokeWidth = 1;
    for (var i = 1; i <= 3; i++) {
      final y = size.height * i / 4;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }
    var peak = 1.0;
    for (final value in inbound) {
      if (value > peak) peak = value;
    }
    for (final value in outbound) {
      if (value > peak) peak = value;
    }
    _line(canvas, size, inbound, peak, inboundColor);
    _line(canvas, size, outbound, peak, outboundColor);
  }

  void _line(
    Canvas canvas,
    Size size,
    List<double> values,
    double peak,
    Color color,
  ) {
    if (values.isEmpty) return;
    final path = Path();
    Offset? last;
    for (var i = 0; i < values.length; i++) {
      final x = values.length == 1
          ? size.width
          : size.width * i / (values.length - 1);
      final y = size.height - (values[i] / peak) * (size.height - 8) - 4;
      final point = Offset(x, y);
      if (i == 0) {
        path.moveTo(point.dx, point.dy);
      } else {
        path.lineTo(point.dx, point.dy);
      }
      last = point;
    }
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round
        ..color = color,
    );
    if (last != null) {
      canvas.drawCircle(last, 3.5, Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(covariant _SparkPainter oldDelegate) {
    return !_same(oldDelegate.inbound, inbound) ||
        !_same(oldDelegate.outbound, outbound) ||
        oldDelegate.inboundColor != inboundColor ||
        oldDelegate.outboundColor != outboundColor ||
        oldDelegate.grid != grid;
  }

  bool _same(List<double> a, List<double> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

List<BandwidthSample> _lastMinute(List<BandwidthSample> history) {
  if (history.isEmpty) return const [];
  final end = history.last.t;
  return [
    for (final sample in history)
      if (sample.t >= end - 60) sample,
  ];
}

double _parseBytes(String raw) {
  final match = RegExp(
    r'([0-9]*\.?[0-9]+)\s*([KMGT]i?B|B)?',
    caseSensitive: false,
  ).firstMatch(raw.trim());
  if (match == null) return 0;
  final value = double.tryParse(match.group(1) ?? '') ?? 0;
  final unit = (match.group(2) ?? 'B').toUpperCase();
  const scale = {
    'B': 1.0,
    'KB': 1000.0,
    'KIB': 1024.0,
    'MB': 1000000.0,
    'MIB': 1048576.0,
    'GB': 1000000000.0,
    'GIB': 1073741824.0,
  };
  return value * (scale[unit] ?? 1);
}
