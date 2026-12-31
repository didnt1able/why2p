import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'contrast.dart';
import 'models.dart';

export 'hop_radar.dart';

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
                child: RepaintBoundary(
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
  bool shouldRepaint(covariant _ChartPainter oldDelegate) {
    return oldDelegate.hover != hover ||
        oldDelegate.inbound != inbound ||
        oldDelegate.outbound != outbound ||
        oldDelegate.grid != grid ||
        oldDelegate.samples.length != samples.length ||
        (samples.isNotEmpty &&
            oldDelegate.samples.isNotEmpty &&
            (oldDelegate.samples.last.t != samples.last.t ||
                oldDelegate.samples.last.inboundBps != samples.last.inboundBps ||
                oldDelegate.samples.last.outboundBps !=
                    samples.last.outboundBps));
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
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.labelLarge,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: 1),
              duration: const Duration(milliseconds: 350),
              builder: (context, t, child) => Opacity(opacity: t, child: child),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  value,
                  maxLines: 1,
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Future<void> copyWithFeedback(
  BuildContext context,
  String value, {
  String? message,
}) async {
  await Clipboard.setData(ClipboardData(text: value));
  if (!context.mounted) return;
  final messenger = ScaffoldMessenger.of(context);
  messenger.clearSnackBars();
  messenger.showSnackBar(SnackBar(content: Text(message ?? 'Copied $value')));
}

class CopyChip extends StatelessWidget {
  const CopyChip({
    super.key,
    required this.label,
    required this.value,
    this.copyValue,
  });
  final String label;
  final String value;
  final String? copyValue;

  @override
  Widget build(BuildContext context) {
    return ActionChip(
      avatar: const Icon(Icons.copy, size: 16),
      label: Text('$label  $value'),
      onPressed: () => copyWithFeedback(context, copyValue ?? value),
    );
  }
}

class StatusPill extends StatelessWidget {
  const StatusPill({super.key, required this.label, this.ok = true, this.icon});
  final String label;
  final bool ok;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = ok
        ? ContrastPalette.okDot(context)
        : ContrastPalette.idleDot(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final text = Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.labelLarge,
          );
          return Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 14, color: color),
                const SizedBox(width: 6),
              ] else ...[
                Container(
                  key: const Key('status-pill-dot'),
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: color,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 8),
              ],
              if (constraints.maxWidth.isFinite)
                Flexible(child: text)
              else
                text,
            ],
          );
        },
      ),
    );
  }
}

class UnsavedChangesBanner extends StatelessWidget {
  const UnsavedChangesBanner({
    super.key,
    required this.message,
    required this.onDiscard,
    required this.onSave,
    this.saveLabel = 'Save & restart',
  });
  final String message;
  final VoidCallback onDiscard;
  final VoidCallback onSave;
  final String saveLabel;

  @override
  Widget build(BuildContext context) {
    final foreground = ContrastPalette.warningForeground(context);
    return Container(
      key: const Key('unsaved-changes-banner'),
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
      decoration: BoxDecoration(
        color: ContrastPalette.warningFill(context),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: ContrastPalette.warningBorder),
      ),
      child: Row(
        children: [
          Icon(
            Icons.warning_amber_rounded,
            key: const Key('unsaved-changes-icon'),
            color: ContrastPalette.warningIcon(context),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(message, style: TextStyle(color: foreground)),
          ),
          TextButton(
            key: const Key('unsaved-discard'),
            onPressed: onDiscard,
            child: const Text('Discard'),
          ),
          const SizedBox(width: 4),
          FilledButton(
            key: const Key('unsaved-save'),
            onPressed: onSave,
            child: Text(saveLabel),
          ),
        ],
      ),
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
    this.subtitle,
    this.actions,
    this.banner,
  });
  final String title;
  final String? subtitle;
  final Widget child;
  final List<Widget>? actions;
  final Widget? banner;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              final titleBlock = Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: Theme.of(context).textTheme.headlineMedium,
                  ),
                  if (subtitle != null && subtitle!.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      subtitle!,
                      style: Theme.of(context).textTheme.bodyMedium
                          ?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                  ],
                ],
              );
              final actionWrap = actions == null || actions!.isEmpty
                  ? null
                  : Wrap(
                      alignment: WrapAlignment.end,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 8,
                      runSpacing: 8,
                      children: actions!,
                    );
              if (actionWrap != null && constraints.maxWidth < 760) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    titleBlock,
                    const SizedBox(height: 10),
                    actionWrap,
                  ],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: titleBlock),
                  if (actionWrap != null) Flexible(child: actionWrap),
                ],
              );
            },
          ),
          const SizedBox(height: 16),
          ?banner,
          Expanded(child: child),
        ],
      ),
    );
  }
}
