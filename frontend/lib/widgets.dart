import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'models.dart';

class StatusOrb extends StatefulWidget {
  const StatusOrb({super.key, required this.state, required this.ready});
  final String state;
  final bool ready;

  @override
  State<StatusOrb> createState() => _StatusOrbState();
}

class _StatusOrbState extends State<StatusOrb>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Color get _color {
    switch (widget.state) {
      case 'running':
        return widget.ready ? const Color(0xFF3DDC97) : const Color(0xFFE0B15A);
      case 'starting':
      case 'stopping':
        return const Color(0xFFE0B15A);
      case 'crashed':
        return const Color(0xFFE57373);
      default:
        return const Color(0xFF8A9A94);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        return CustomPaint(
          size: const Size(86, 86),
          painter: _OrbPainter(progress: _controller.value, color: _color),
        );
      },
    );
  }
}

class _OrbPainter extends CustomPainter {
  _OrbPainter({required this.progress, required this.color});
  final double progress;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final pulse = 0.55 + 0.45 * math.sin(progress * math.pi * 2);
    final glow = Paint()
      ..color = color.withValues(alpha: 0.18 + 0.16 * pulse)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 16);
    canvas.drawCircle(center, 28 + 6 * pulse, glow);
    canvas.drawCircle(center, 18, Paint()..color = color);
    canvas.drawCircle(
      center.translate(-5, -5),
      5,
      Paint()..color = Colors.white.withValues(alpha: 0.45),
    );
  }

  @override
  bool shouldRepaint(covariant _OrbPainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.color != color;
}

class BandwidthChart extends StatefulWidget {
  const BandwidthChart({super.key, required this.samples});
  final List<BandwidthSample> samples;

  @override
  State<BandwidthChart> createState() => _BandwidthChartState();
}

class _BandwidthChartState extends State<BandwidthChart> {
  String timeframe = '5m';
  int? hover;

  List<BandwidthSample> get _visible {
    final now = widget.samples.isEmpty ? 0 : widget.samples.last.t;
    final window = switch (timeframe) {
      '1m' => 60,
      '15m' => 900,
      '1h' => 3600,
      _ => 300,
    };
    return widget.samples
        .where((s) => now == 0 || s.t >= now - window)
        .toList();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final samples = _visible;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          children: [
            for (final tf in ['1m', '5m', '15m', '1h'])
              ChoiceChip(
                key: Key('tf-$tf'),
                label: Text(tf),
                selected: timeframe == tf,
                onSelected: (_) => setState(() => timeframe = tf),
              ),
          ],
        ),
        const SizedBox(height: 8),
        LayoutBuilder(
          builder: (context, constraints) {
            return MouseRegion(
              onHover: (e) {
                if (samples.length < 2) return;
                final width = constraints.maxWidth <= 0
                    ? 1.0
                    : constraints.maxWidth;
                final i = ((e.localPosition.dx / width) * (samples.length - 1))
                    .round()
                    .clamp(0, samples.length - 1);
                setState(() => hover = i);
              },
              onExit: (_) => setState(() => hover = null),
              child: SizedBox(
                height: 160,
                width: double.infinity,
                child: CustomPaint(
                  painter: _ChartPainter(
                    samples: samples,
                    inbound: scheme.primary,
                    outbound: scheme.tertiary,
                    grid: scheme.outlineVariant,
                    hover: hover,
                  ),
                  child: const SizedBox.expand(),
                ),
              ),
            );
          },
        ),
        if (hover != null && hover! < samples.length)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              '${DateTime.fromMillisecondsSinceEpoch(samples[hover!].t * 1000).toLocal()}  ·  in ${formatRate(samples[hover!].inboundBps)}  ·  out ${formatRate(samples[hover!].outboundBps)}',
              key: const Key('chart-tooltip'),
            ),
          ),
      ],
    );
  }
}

class _ChartPainter extends CustomPainter {
  _ChartPainter({
    required this.samples,
    required this.inbound,
    required this.outbound,
    required this.grid,
    this.hover,
  });
  final List<BandwidthSample> samples;
  final Color inbound;
  final Color outbound;
  final Color grid;
  final int? hover;

  @override
  void paint(Canvas canvas, Size size) {
    final gridPaint = Paint()
      ..color = grid
      ..strokeWidth = 1;
    for (var i = 1; i < 4; i++) {
      final y = size.height * i / 4;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }
    if (samples.length < 2) return;
    var maxV = 1.0;
    for (final s in samples) {
      maxV = math.max(maxV, math.max(s.inboundBps, s.outboundBps));
    }
    Path pathFor(double Function(BandwidthSample s) pick) {
      final path = Path();
      for (var i = 0; i < samples.length; i++) {
        final x = size.width * i / (samples.length - 1);
        final y =
            size.height - (pick(samples[i]) / maxV) * (size.height - 8) - 4;
        if (i == 0) {
          path.moveTo(x, y);
        } else {
          path.lineTo(x, y);
        }
      }
      return path;
    }

    void fill(Path line, Color color) {
      final fill = Path.from(line)
        ..lineTo(size.width, size.height)
        ..lineTo(0, size.height)
        ..close();
      canvas.drawPath(fill, Paint()..color = color.withValues(alpha: 0.16));
      canvas.drawPath(
        line,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.2,
      );
    }

    fill(pathFor((s) => s.inboundBps), inbound);
    fill(pathFor((s) => s.outboundBps), outbound);
    if (hover != null && samples.length > 1 && hover! < samples.length) {
      final x = size.width * hover! / (samples.length - 1);
      canvas.drawLine(
        Offset(x, 0),
        Offset(x, size.height),
        Paint()..color = grid,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _ChartPainter oldDelegate) => true;
}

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

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2200),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final inbound = _of('inbound');
    final outbound = _of('outbound');
    final transit = _of('transit');
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, _) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Tunnel activity',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 4),
              Text(
                'Inbound ${inbound.length}   Outbound ${outbound.length}   Transit ${transit.length}',
              ),
              const SizedBox(height: 12),
              _lane(
                keyName: 'lane-inbound',
                title: 'Inbound',
                caption: 'Gateway → Hop → You',
                tunnels: inbound,
                color: scheme.primary,
              ),
              _lane(
                keyName: 'lane-outbound',
                title: 'Outbound',
                caption: 'You → Hop → Endpoint',
                tunnels: outbound,
                color: scheme.tertiary,
              ),
              _lane(
                keyName: 'lane-transit',
                title: 'Transit',
                caption: 'Peer → You → Peer',
                tunnels: transit,
                color: scheme.secondary,
              ),
              const SizedBox(height: 8),
              Text(
                'Gateway   Hop   You   Endpoint   Peer',
                style: Theme.of(context).textTheme.labelMedium,
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<LiveTunnel> _of(String direction) =>
      widget.tunnels.where((t) => t.direction == direction).toList();

  Widget _lane({
    required String keyName,
    required String title,
    required String caption,
    required List<LiveTunnel> tunnels,
    required Color color,
  }) {
    return Padding(
      key: Key(keyName),
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: Theme.of(context).textTheme.titleSmall),
          Text(caption, style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 6),
          if (tunnels.isEmpty)
            Text(
              'No $title tunnels',
              style: Theme.of(context).textTheme.bodySmall,
            )
          else
            for (final tunnel in tunnels) _route(tunnel, color),
        ],
      ),
    );
  }

  Widget _route(LiveTunnel tunnel, Color color) {
    final open = selected == tunnel.id;
    return InkWell(
      key: Key('route-${tunnel.id}'),
      onTap: () => setState(() => selected = open ? null : tunnel.id),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 4,
              runSpacing: 4,
              children: [
                for (var i = 0; i < tunnel.hops.length; i++) ...[
                  if (i > 0) _packet(color, i, tunnel.hops.length),
                  _node(tunnel.hops[i], color),
                ],
              ],
            ),
            if (open)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  '${tunnel.id} · ${tunnel.state} · ${tunnel.bytes.isEmpty ? 'no byte count' : tunnel.bytes} · ${tunnel.hops.map((h) => h.label).join(' → ')}',
                  key: Key('route-detail-${tunnel.id}'),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _node(LiveHop hop, Color color) {
    final you = hop.label == 'You';
    final fg = you ? color : null;
    return Tooltip(
      message: '${hop.role}: ${hop.label}',
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: you
                  ? color.withValues(alpha: 0.18)
                  : color.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: color.withValues(alpha: you ? 0.9 : 0.45),
              ),
            ),
            child: Text(
              hop.label,
              style: TextStyle(color: fg, fontWeight: FontWeight.w600),
            ),
          ),
          Text(hop.role, style: Theme.of(context).textTheme.labelSmall),
        ],
      ),
    );
  }

  Widget _packet(Color color, int index, int hops) {
    final slot = (_controller.value * hops).floor() % hops;
    final lit = slot == index;
    return Icon(
      Icons.arrow_right_alt,
      size: 18,
      color: color.withValues(alpha: lit ? 1 : 0.28),
    );
  }
}

class MetricTile extends StatelessWidget {
  const MetricTile({
    super.key,
    required this.label,
    required this.value,
    this.icon,
  });
  final String label;
  final String value;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                if (icon != null) Icon(icon, size: 18, color: scheme.primary),
                if (icon != null) const SizedBox(width: 8),
                Text(label, style: Theme.of(context).textTheme.labelLarge),
              ],
            ),
            const SizedBox(height: 10),
            TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: 1),
              duration: const Duration(milliseconds: 350),
              builder: (context, t, child) => Opacity(opacity: t, child: child),
              child: Text(
                value,
                style: Theme.of(context).textTheme.headlineSmall,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class CopyChip extends StatelessWidget {
  const CopyChip({super.key, required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return ActionChip(
      avatar: const Icon(Icons.copy, size: 16),
      label: Text('$label  $value'),
      onPressed: () async {
        await Clipboard.setData(ClipboardData(text: value));
        if (context.mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text('Copied $value')));
        }
      },
    );
  }
}

class HoverCard extends StatefulWidget {
  const HoverCard({super.key, required this.child, this.onTap});
  final Widget child;
  final VoidCallback? onTap;

  @override
  State<HoverCard> createState() => _HoverCardState();
}

class _HoverCardState extends State<HoverCard> {
  bool hover = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) => setState(() => hover = true),
      onExit: (_) => setState(() => hover = false),
      child: AnimatedScale(
        scale: hover ? 1.01 : 1,
        duration: const Duration(milliseconds: 140),
        child: Card(
          child: InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: widget.onTap,
            child: widget.child,
          ),
        ),
      ),
    );
  }
}

class PageFrame extends StatelessWidget {
  const PageFrame({
    super.key,
    required this.title,
    required this.child,
    this.actions,
  });
  final String title;
  final Widget child;
  final List<Widget>? actions;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(title, style: Theme.of(context).textTheme.headlineMedium),
              const Spacer(),
              ...?actions,
            ],
          ),
          const SizedBox(height: 16),
          Expanded(child: child),
        ],
      ),
    );
  }
}
