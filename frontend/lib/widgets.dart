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
  const TunnelVisualizer({
    super.key,
    required this.inbound,
    required this.outbound,
    required this.transit,
  });
  final int inbound;
  final int outbound;
  final int transit;

  @override
  State<TunnelVisualizer> createState() => _TunnelVisualizerState();
}

class _TunnelVisualizerState extends State<TunnelVisualizer>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1800),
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
            const SizedBox(height: 12),
            AnimatedBuilder(
              animation: _controller,
              builder: (context, _) => CustomPaint(
                painter: _TunnelPainter(
                  progress: _controller.value,
                  inbound: widget.inbound,
                  outbound: widget.outbound,
                  transit: widget.transit,
                  color: scheme.primary,
                ),
                child: const SizedBox(height: 92, width: double.infinity),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Inbound ${widget.inbound}   Outbound ${widget.outbound}   Transit ${widget.transit}',
            ),
          ],
        ),
      ),
    );
  }
}

class _TunnelPainter extends CustomPainter {
  _TunnelPainter({
    required this.progress,
    required this.inbound,
    required this.outbound,
    required this.transit,
    required this.color,
  });
  final double progress;
  final int inbound;
  final int outbound;
  final int transit;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    void lane(double y, int count, Color c) {
      final paint = Paint()
        ..color = c
        ..strokeWidth = 3
        ..style = PaintingStyle.stroke;
      canvas.drawLine(Offset(12, y), Offset(size.width - 12, y), paint);
      final hops = math.max(3, math.min(6, count == 0 ? 3 : count));
      for (var i = 0; i < hops; i++) {
        final x = 12 + (size.width - 24) * ((i + progress) % hops) / hops;
        canvas.drawCircle(Offset(x, y), 5, Paint()..color = c);
      }
    }

    lane(22, inbound, color);
    lane(46, outbound, color.withValues(alpha: 0.75));
    lane(70, transit, color.withValues(alpha: 0.5));
  }

  @override
  bool shouldRepaint(covariant _TunnelPainter oldDelegate) => true;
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
