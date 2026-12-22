import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'models.dart';

const _inboundColor = Color(0xFF2DD4BF);
const _outboundColor = Color(0xFF818CF8);
const _transitColor = Color(0xFFF59E0B);

class TunnelVisualizer extends StatefulWidget {
  const TunnelVisualizer({super.key, required this.tunnels});
  final List<LiveTunnel> tunnels;

  @override
  State<TunnelVisualizer> createState() => _TunnelVisualizerState();
}

class _TunnelVisualizerState extends State<TunnelVisualizer>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  String? selected;
  String? hovered;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2800),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _select(String id) {
    setState(() => selected = selected == id ? null : id);
  }

  @override
  Widget build(BuildContext context) {
    final inbound = _of('inbound');
    final outbound = _of('outbound');
    final transit = _of('transit');
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Tunnel activity',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 4),
            Text(
              'Concentric hop radar  ·  Inbound ${inbound.length}   Outbound ${outbound.length}   Transit ${transit.length}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            AnimatedBuilder(
              animation: _controller,
              builder: (context, _) {
                return LayoutBuilder(
                  builder: (context, constraints) {
                    final radar = _radar();
                    final panel = _breakdown(inbound, outbound, transit);
                    if (constraints.maxWidth < 860) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [radar, const SizedBox(height: 12), panel],
                      );
                    }
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(flex: 3, child: radar),
                        const SizedBox(width: 16),
                        Expanded(flex: 2, child: panel),
                      ],
                    );
                  },
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  List<LiveTunnel> _of(String direction) =>
      widget.tunnels.where((t) => t.direction == direction).toList();

  Widget _radar() {
    LiveTunnel? current;
    for (final tunnel in widget.tunnels) {
      if (tunnel.id == selected) current = tunnel;
    }
    return Column(
      key: const Key('hop-radar'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 400,
          width: double.infinity,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final size = Size(constraints.maxWidth, constraints.maxHeight);
              final layout = _layoutRadar(size, widget.tunnels);
              final scheme = Theme.of(context).colorScheme;
              return Stack(
                children: [
                  Positioned.fill(
                    child: CustomPaint(
                      painter: _GarlicRadarPainter(
                        layout: layout,
                        t: _controller.value,
                        selected: selected,
                        hovered: hovered,
                        core: scheme.primary,
                        onCore: scheme.onPrimary,
                        label: scheme.onSurface,
                      ),
                    ),
                  ),
                  for (var hop = 1; hop <= layout.rings; hop++)
                    Positioned(
                      left: layout.center.dx - 96,
                      top: layout.center.dy - layout.radius(hop) - 18,
                      width: 192,
                      child: IgnorePointer(
                        child: Text(
                          hop == layout.rings
                              ? 'HOP $hop (GATEWAY / ENDPOINT)'
                              : 'HOP $hop',
                          textAlign: TextAlign.center,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: hop == layout.rings ? 10 : 11,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.4,
                            color: scheme.onSurface.withValues(alpha: 0.72),
                          ),
                        ),
                      ),
                    ),
                  for (final chain in layout.chains)
                    Positioned(
                      left: (chain.hit.dx - 18)
                          .clamp(0.0, math.max(0.0, size.width - 36))
                          .toDouble(),
                      top: (chain.hit.dy - 18)
                          .clamp(0.0, math.max(0.0, size.height - 36))
                          .toDouble(),
                      child: MouseRegion(
                        onEnter: (_) => setState(() => hovered = chain.id),
                        onExit: (_) {
                          if (hovered == chain.id) {
                            setState(() => hovered = null);
                          }
                        },
                        child: GestureDetector(
                          key: Key('radar-hit-${chain.id}'),
                          behavior: HitTestBehavior.opaque,
                          onTap: () => _select(chain.id),
                          child: const SizedBox(width: 36, height: 36),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
        if (current != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              '${current.id} · ${current.state} · ${current.bytes.isEmpty ? 'no byte count' : current.bytes}',
              key: Key('radar-selected-${current.id}'),
            ),
          ),
      ],
    );
  }

  Widget _breakdown(
    List<LiveTunnel> inbound,
    List<LiveTunnel> outbound,
    List<LiveTunnel> transit,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Live Tunnel Breakdown',
          style: Theme.of(context).textTheme.titleSmall,
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            _stat(
              keyName: 'lane-inbound',
              title: 'INBOUND',
              count: inbound.length,
              footnote: _avgHops(inbound),
              color: _inboundColor,
            ),
            const SizedBox(width: 8),
            _stat(
              keyName: 'lane-outbound',
              title: 'OUTBOUND',
              count: outbound.length,
              footnote: _avgHops(outbound),
              color: _outboundColor,
            ),
            const SizedBox(width: 8),
            _stat(
              keyName: 'lane-transit',
              title: 'TRANSIT',
              count: transit.length,
              footnote: transit.isEmpty ? 'idle' : 'relaying',
              color: _transitColor,
            ),
          ],
        ),
        const SizedBox(height: 10),
        Text('Active Chains', style: Theme.of(context).textTheme.labelLarge),
        const SizedBox(height: 6),
        SizedBox(
          height: 240,
          child: widget.tunnels.isEmpty
              ? const Align(
                  alignment: Alignment.topLeft,
                  child: Text('No live tunnels'),
                )
              : ListView(
                  children: [
                    for (final tunnel in widget.tunnels) _chainRow(tunnel),
                  ],
                ),
        ),
      ],
    );
  }

  Widget _stat({
    required String keyName,
    required String title,
    required int count,
    required String footnote,
    required Color color,
  }) {
    return Expanded(
      child: Card(
        key: Key(keyName),
        color: color.withValues(alpha: 0.14),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  color: color,
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.6,
                ),
              ),
              Text('$count', style: Theme.of(context).textTheme.titleLarge),
              Text(footnote, style: Theme.of(context).textTheme.bodySmall),
            ],
          ),
        ),
      ),
    );
  }

  Widget _chainRow(LiveTunnel tunnel) {
    final open = selected == tunnel.id;
    final color = _directionColor(tunnel.direction);
    return MouseRegion(
      onEnter: (_) => setState(() => hovered = tunnel.id),
      onExit: (_) {
        if (hovered == tunnel.id) setState(() => hovered = null);
      },
      child: InkWell(
        key: Key('route-${tunnel.id}'),
        onTap: () => _select(tunnel.id),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          margin: const EdgeInsets.only(bottom: 6),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            color: open
                ? color.withValues(alpha: 0.16)
                : color.withValues(alpha: 0.05),
            border: Border.all(
              color: color.withValues(alpha: open ? 0.9 : 0.25),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(_chainLine(tunnel)),
              if (open)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    '${tunnel.id} · ${tunnel.state} · ${tunnel.bytes.isEmpty ? 'no byte count' : tunnel.bytes}',
                    key: Key('route-detail-${tunnel.id}'),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

String _avgHops(List<LiveTunnel> tunnels) {
  if (tunnels.isEmpty) return 'avg —';
  final total = tunnels.fold<int>(0, (sum, tunnel) => sum + tunnel.hops.length);
  final avg = total / tunnels.length;
  final shown = avg == avg.roundToDouble()
      ? avg.toStringAsFixed(0)
      : avg.toStringAsFixed(1);
  return 'avg $shown hops';
}

String _chainLine(LiveTunnel tunnel) {
  final prefix = switch (tunnel.direction) {
    'inbound' => 'IN',
    'outbound' => 'OUT',
    'transit' => 'TR',
    _ => tunnel.direction.toUpperCase(),
  };
  final hops = tunnel.hops
      .map((hop) => hop.label == 'You' ? 'YOU' : hop.label)
      .join(' → ');
  return '$prefix  $hops';
}

Color _directionColor(String direction) {
  return switch (direction) {
    'inbound' => _inboundColor,
    'outbound' => _outboundColor,
    'transit' => _transitColor,
    _ => const Color(0xFF94A3B8),
  };
}

double _byteWeight(String raw) {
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

class _RadarLayout {
  _RadarLayout({
    required this.center,
    required this.rings,
    required this.maxR,
    required this.chains,
  });

  final Offset center;
  final int rings;
  final double maxR;
  final List<_ChainGeom> chains;

  double radius(int hop) => rings == 0 ? 0 : maxR * hop / rings;
}

class _ChainGeom {
  _ChainGeom({
    required this.id,
    required this.direction,
    required this.state,
    required this.bytes,
    required this.points,
    required this.labels,
    required this.hit,
    required this.color,
    required this.bend,
  });

  final String id;
  final String direction;
  final String state;
  final String bytes;
  final List<Offset> points;
  final List<String> labels;
  final Offset hit;
  final Color color;
  final double bend;
}

int _ringCount(List<LiveTunnel> tunnels) {
  var remote = 0;
  for (final tunnel in tunnels) {
    final count = tunnel.hops.where((hop) => hop.label != 'You').length;
    if (count > remote) remote = count;
  }
  if (remote <= 3) return 3;
  return 4;
}

_RadarLayout _layoutRadar(Size size, List<LiveTunnel> tunnels) {
  final center = Offset(size.width / 2, size.height / 2 + 8);
  final maxR = math.min(size.width, size.height) * 0.36;
  final rings = _ringCount(tunnels);
  final layout = _RadarLayout(
    center: center,
    rings: rings,
    maxR: maxR,
    chains: const [],
  );
  final grouped = <String, List<LiveTunnel>>{
    'inbound': [],
    'outbound': [],
    'transit': [],
  };
  for (final tunnel in tunnels) {
    grouped.putIfAbsent(tunnel.direction, () => []).add(tunnel);
  }
  final chains = <_ChainGeom>[];
  for (final entry in grouped.entries) {
    final items = entry.value;
    for (var i = 0; i < items.length; i++) {
      final angle = _fanAngle(entry.key, i, items.length);
      final placed = _pointsFor(layout, items[i], angle);
      chains.add(placed);
    }
  }
  return _RadarLayout(center: center, rings: rings, maxR: maxR, chains: chains);
}

double _fanAngle(String direction, int index, int count) {
  final base = switch (direction) {
    'inbound' => math.pi,
    'outbound' => 0.0,
    _ => math.pi / 2,
  };
  const span = 1.05;
  if (count <= 1) return base;
  final step = span / (count - 1);
  return base - span / 2 + step * index;
}

_ChainGeom _pointsFor(_RadarLayout layout, LiveTunnel tunnel, double angle) {
  Offset at(int ring, double ang) {
    final r = layout.radius(ring.clamp(1, layout.rings));
    return Offset(
      layout.center.dx + math.cos(ang) * r,
      layout.center.dy + math.sin(ang) * r,
    );
  }

  final hops = tunnel.hops;
  final you = hops.indexWhere((hop) => hop.label == 'You');
  final points = <Offset>[];
  final labels = <String>[];
  void addHop(Offset point, String label) {
    points.add(point);
    labels.add(label == 'You' ? 'YOU' : label);
  }

  if (tunnel.direction == 'outbound') {
    addHop(layout.center, 'YOU');
    var ring = 1;
    final start = you < 0 ? 0 : you + 1;
    for (var i = start; i < hops.length; i++, ring++) {
      addHop(at(ring, angle), hops[i].label);
    }
  } else if (tunnel.direction == 'transit') {
    final before = you < 0 ? hops : hops.sublist(0, you);
    final after = you < 0 ? const <LiveHop>[] : hops.sublist(you + 1);
    for (var i = 0; i < before.length; i++) {
      final ring = before.length - i;
      addHop(at(ring, angle - 0.42), before[i].label);
    }
    addHop(layout.center, 'YOU');
    for (var i = 0; i < after.length; i++) {
      addHop(at(i + 1, angle + 0.42), after[i].label);
    }
  } else {
    final before = you < 0 ? hops : hops.sublist(0, you);
    for (var i = 0; i < before.length; i++) {
      final ring = before.length - i;
      addHop(at(ring, angle), before[i].label);
    }
    addHop(layout.center, 'YOU');
  }
  if (points.isEmpty) addHop(layout.center, 'YOU');
  final hit = tunnel.direction == 'outbound' ? points.last : points.first;
  return _ChainGeom(
    id: tunnel.id,
    direction: tunnel.direction,
    state: tunnel.state,
    bytes: tunnel.bytes,
    points: points,
    labels: labels,
    hit: hit,
    color: _directionColor(tunnel.direction),
    bend: switch (tunnel.direction) {
      'inbound' => 22,
      'outbound' => -22,
      _ => 14,
    },
  );
}

class _GarlicRadarPainter extends CustomPainter {
  _GarlicRadarPainter({
    required this.layout,
    required this.t,
    required this.selected,
    required this.hovered,
    required this.core,
    required this.onCore,
    required this.label,
  });

  final _RadarLayout layout;
  final double t;
  final String? selected;
  final String? hovered;
  final Color core;
  final Color onCore;
  final Color label;

  @override
  void paint(Canvas canvas, Size size) {
    final center = layout.center;
    final breathe = 1 + 0.05 * math.sin(t * math.pi * 2);
    final halo = Paint()
      ..color = core.withValues(alpha: 0.16)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 22);
    canvas.drawCircle(center, 46 * breathe, halo);

    final ringPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..color = label.withValues(alpha: 0.28);
    for (var hop = 1; hop <= layout.rings; hop++) {
      _dashedCircle(canvas, center, layout.radius(hop), ringPaint);
    }

    final sweep = t * math.pi * 2;
    canvas.save();
    final clip = Path()
      ..moveTo(center.dx, center.dy)
      ..arcTo(
        Rect.fromCircle(center: center, radius: layout.maxR),
        sweep,
        0.62,
        false,
      )
      ..close();
    canvas.clipPath(clip);
    canvas.drawCircle(
      center,
      layout.maxR,
      Paint()
        ..shader = RadialGradient(
          colors: [core.withValues(alpha: 0.02), core.withValues(alpha: 0.20)],
        ).createShader(Rect.fromCircle(center: center, radius: layout.maxR)),
    );
    canvas.restore();

    final focusOn = selected != null || hovered != null;
    for (final chain in layout.chains) {
      final hot = chain.id == selected || chain.id == hovered;
      final dim = focusOn && !hot;
      final expiring = chain.state.toLowerCase().contains('expir');
      final building = chain.state.toLowerCase().contains('build');
      var alpha = hot ? 1.0 : (dim ? 0.16 : 0.82);
      if (expiring) alpha *= 0.45;
      final color = chain.color.withValues(alpha: alpha);
      final path = _curve(chain.points, chain.bend);
      if (hot) {
        canvas.drawPath(
          path,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 8
            ..strokeCap = StrokeCap.round
            ..color = color.withValues(alpha: 0.35)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8),
        );
      }
      final stroke = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = hot ? 2.8 : 1.8
        ..strokeCap = StrokeCap.round
        ..color = color;
      if (building) {
        _dashedPath(canvas, path, stroke, t * 36);
      } else {
        canvas.drawPath(path, stroke);
      }
      for (var i = 0; i < chain.points.length; i++) {
        if (chain.labels[i] == 'YOU') continue;
        canvas.drawCircle(
          chain.points[i],
          hot ? 5 : 3.5,
          Paint()..color = color,
        );
        _paintLabel(canvas, chain.points[i], center, chain.labels[i], color);
      }
      final cadence = _cadence(chain.bytes);
      _pulse(canvas, path, (t * cadence) % 1, color);
      _pulse(
        canvas,
        path,
        (t * cadence + 0.5) % 1,
        color.withValues(alpha: alpha * 0.7),
      );
    }

    final coreRadius = 26 * breathe;
    canvas.drawCircle(
      center,
      coreRadius,
      Paint()
        ..shader = RadialGradient(
          colors: [core.withValues(alpha: 0.95), core.withValues(alpha: 0.55)],
        ).createShader(Rect.fromCircle(center: center, radius: coreRadius)),
    );
    canvas.drawCircle(
      center,
      coreRadius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = onCore.withValues(alpha: 0.85),
    );
    final you = TextPainter(
      text: TextSpan(
        text: 'YOU',
        style: TextStyle(
          color: onCore,
          fontWeight: FontWeight.w800,
          fontSize: 12,
          letterSpacing: 1.1,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    you.paint(canvas, center - Offset(you.width / 2, you.height / 2));
  }

  double _cadence(String bytes) {
    final weight = _byteWeight(bytes);
    if (weight <= 0) return 0.75;
    return (0.55 + math.log(weight + 1) / 9).clamp(0.55, 1.7);
  }

  @override
  bool shouldRepaint(covariant _GarlicRadarPainter oldDelegate) => true;
}

Path _curve(List<Offset> points, double bend) {
  final path = Path();
  if (points.isEmpty) return path;
  path.moveTo(points.first.dx, points.first.dy);
  for (var i = 0; i < points.length - 1; i++) {
    final a = points[i];
    final b = points[i + 1];
    final dx = b.dx - a.dx;
    final dy = b.dy - a.dy;
    final len = math.sqrt(dx * dx + dy * dy);
    final nx = len == 0 ? 0.0 : -dy / len * bend;
    final ny = len == 0 ? 0.0 : dx / len * bend;
    final mid = Offset((a.dx + b.dx) / 2 + nx, (a.dy + b.dy) / 2 + ny);
    path.quadraticBezierTo(mid.dx, mid.dy, b.dx, b.dy);
  }
  return path;
}

void _dashedCircle(Canvas canvas, Offset center, double radius, Paint paint) {
  final path = Path()..addOval(Rect.fromCircle(center: center, radius: radius));
  for (final metric in path.computeMetrics()) {
    var dist = 0.0;
    while (dist < metric.length) {
      canvas.drawPath(
        metric.extractPath(dist, math.min(dist + 8, metric.length)),
        paint,
      );
      dist += 14;
    }
  }
}

void _dashedPath(Canvas canvas, Path path, Paint paint, double offset) {
  for (final metric in path.computeMetrics()) {
    var dist = offset % 18;
    while (dist < metric.length) {
      canvas.drawPath(
        metric.extractPath(dist, math.min(dist + 9, metric.length)),
        paint,
      );
      dist += 18;
    }
  }
}

void _pulse(Canvas canvas, Path path, double phase, Color color) {
  for (final metric in path.computeMetrics()) {
    final head = phase * metric.length;
    for (var i = 0; i < 5; i++) {
      final dist = head - i * 11;
      if (dist < 0) continue;
      final tangent = metric.getTangentForOffset(dist);
      if (tangent == null) continue;
      canvas.drawCircle(
        tangent.position,
        4.5 - i * 0.45,
        Paint()
          ..color = color.withValues(alpha: (1 - i / 5) * 0.95)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.5),
      );
    }
  }
}

void _paintLabel(
  Canvas canvas,
  Offset at,
  Offset center,
  String text,
  Color color,
) {
  final painter = TextPainter(
    text: TextSpan(
      text: text,
      style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w700),
    ),
    textDirection: TextDirection.ltr,
  )..layout();
  final delta = at - center;
  final len = delta.distance;
  final outward = len == 0 ? const Offset(0, -1) : delta / len;
  final pos = at + outward * 16 - Offset(painter.width / 2, painter.height / 2);
  painter.paint(canvas, pos);
}
