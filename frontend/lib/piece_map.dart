import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'models.dart';

const double kPieceMapBarHeight = 28;

/// Decode a hex piece bitfield using the same MSB-first packing as the backend.
List<bool> decodePieceBitfield(String hex, int count) {
  final bits = List<bool>.filled(count < 0 ? 0 : count, false);
  if (count <= 0) return bits;
  final clean = hex.trim();
  if (clean.isEmpty) return bits;
  final bytes = <int>[];
  for (var i = 0; i + 1 < clean.length; i += 2) {
    final value = int.tryParse(clean.substring(i, i + 2), radix: 16);
    if (value == null) return bits;
    bytes.add(value);
  }
  for (var i = 0; i < count; i++) {
    final byteIndex = i ~/ 8;
    if (byteIndex >= bytes.length) break;
    bits[i] = (bytes[byteIndex] & (1 << (7 - (i % 8)))) != 0;
  }
  return bits;
}

String encodePieceBitfield(List<bool> have) {
  if (have.isEmpty) return '';
  final bytes = List<int>.filled((have.length + 7) ~/ 8, 0);
  for (var i = 0; i < have.length; i++) {
    if (have[i]) {
      bytes[i ~/ 8] |= 1 << (7 - (i % 8));
    }
  }
  return [
    for (final value in bytes) value.toRadixString(16).padLeft(2, '0'),
  ].join();
}

List<int> parseActivePieces(Map<String, dynamic> pieces) {
  final raw =
      pieces['activePieces'] ??
      pieces['downloadingPieces'] ??
      pieces['active_pieces'] ??
      pieces['downloading_pieces'];
  if (raw is! List) return const [];
  final seen = <int>{};
  final out = <int>[];
  for (final value in raw) {
    final index = (value as num?)?.toInt();
    if (index == null || index < 0 || seen.contains(index)) continue;
    seen.add(index);
    out.add(index);
  }
  out.sort();
  return out;
}

class PieceBucket {
  const PieceBucket({
    required this.start,
    required this.end,
    required this.done,
    required this.active,
    required this.total,
  });

  final int start;
  final int end;
  final int done;
  final int active;
  final int total;

  bool get fullyDone => total > 0 && done == total && active == 0;
  bool get missing => done == 0 && active == 0;
  bool get partial => done > 0 && done < total;
  double get doneRatio => total <= 0 ? 0 : done / total;
}

int pieceMapColumnCount(double width) {
  if (width <= 0) return 1;
  return math.max(1, width.floor());
}

/// Map [count] pieces onto [columns] buckets, covering every piece exactly once
/// when columns <= count, and stretching pieces when columns > count.
List<PieceBucket> bucketPieces({
  required List<bool> have,
  required Iterable<int> active,
  required int columns,
}) {
  final count = have.length;
  if (count <= 0 || columns <= 0) return const [];
  final activeSet = active.toSet();
  final out = <PieceBucket>[];
  for (var col = 0; col < columns; col++) {
    var start = (col * count) ~/ columns;
    var end = ((col + 1) * count) ~/ columns;
    if (end <= start) {
      start = math.min(start, count - 1);
      end = start + 1;
    }
    if (end > count) end = count;
    var done = 0;
    var activeCount = 0;
    for (var i = start; i < end; i++) {
      if (have[i]) {
        done++;
      } else if (activeSet.contains(i)) {
        activeCount++;
      }
    }
    out.add(
      PieceBucket(
        start: start,
        end: end,
        done: done,
        active: activeCount,
        total: end - start,
      ),
    );
  }
  return out;
}

String pieceBucketTooltip(PieceBucket bucket) {
  if (bucket.total <= 0) return 'No pieces';
  if (bucket.total == 1) {
    final index = bucket.start;
    if (bucket.active > 0) return 'Piece #$index · Downloading';
    if (bucket.done == 1) return 'Piece #$index · Done';
    return 'Piece #$index · Missing';
  }
  final last = bucket.end - 1;
  final pct = ((bucket.done * 1000) / bucket.total).round() / 10;
  final pctLabel = pct == pct.roundToDouble()
      ? pct.toStringAsFixed(0)
      : pct.toStringAsFixed(1);
  final range =
      'Pieces ${formatCount(bucket.start)}–${formatCount(last)} · ${formatCount(bucket.done)} of ${formatCount(bucket.total)} done ($pctLabel%)';
  if (bucket.active > 0) {
    return '$range · ${formatCount(bucket.active)} downloading';
  }
  return range;
}

String formatPieceLength(int bytes) {
  if (bytes <= 0) return '0 B';
  if (bytes % (1024 * 1024) == 0) {
    return '${bytes ~/ (1024 * 1024)} MiB';
  }
  if (bytes % 1024 == 0) {
    return '${bytes ~/ 1024} KiB';
  }
  return formatBytes(bytes);
}

class PieceMapSummary {
  const PieceMapSummary({
    required this.count,
    required this.have,
    required this.missing,
    required this.downloading,
    required this.pieceLength,
  });

  final int count;
  final int have;
  final int missing;
  final int downloading;
  final int pieceLength;

  double get percent => count <= 0 ? 0 : (have * 1000 / count).round() / 10;

  String get line {
    final pct = percent == percent.roundToDouble()
        ? percent.toStringAsFixed(0)
        : percent.toStringAsFixed(1);
    return '${formatCount(have)} / ${formatCount(count)} pieces · $pct% · ${formatPieceLength(pieceLength)} each · ${formatCount(downloading)} downloading · ${formatCount(missing)} missing';
  }
}

PieceMapSummary summarizePieces({
  required List<bool> have,
  required List<int> active,
  required int pieceLength,
}) {
  var held = 0;
  for (final bit in have) {
    if (bit) held++;
  }
  final downloading = [
    for (final index in active)
      if (index >= 0 && index < have.length && !have[index]) index,
  ].length;
  return PieceMapSummary(
    count: have.length,
    have: held,
    missing: have.length - held,
    downloading: downloading,
    pieceLength: pieceLength,
  );
}

class PieceMapColors {
  const PieceMapColors({
    required this.done,
    required this.missing,
    required this.downloading,
    required this.border,
    required this.hover,
  });

  final Color done;
  final Color missing;
  final Color downloading;
  final Color border;
  final Color hover;

  factory PieceMapColors.of(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return PieceMapColors(
      done: scheme.primary,
      missing: dark ? const Color(0xFF1A2220) : scheme.surfaceContainerHighest,
      downloading: const Color(0xFFE0A100),
      border: scheme.outlineVariant.withValues(alpha: dark ? 0.7 : 0.9),
      hover: scheme.onSurface.withValues(alpha: 0.28),
    );
  }

  Color bucketColor(PieceBucket bucket) {
    if (bucket.active > 0) return downloading;
    if (bucket.fullyDone) return done;
    if (bucket.done <= 0) return missing;
    return Color.lerp(missing, done, bucket.doneRatio.clamp(0.0, 1.0))!;
  }
}

class PieceMapView extends StatefulWidget {
  const PieceMapView({
    super.key,
    required this.pieces,
  });

  final Map<String, dynamic> pieces;

  @override
  State<PieceMapView> createState() => _PieceMapViewState();
}

class _PieceMapViewState extends State<PieceMapView> {
  int? _hoverColumn;
  String? _hoverText;
  List<bool> _have = const [];
  List<int> _active = const [];
  PieceMapSummary? _summary;
  String _cacheKey = '';
  List<PieceBucket> _buckets = const [];
  int _bucketColumns = 0;
  String _bucketKey = '';

  void _syncCache() {
    final pieces = widget.pieces;
    final count = (pieces['count'] as num?)?.toInt() ?? 0;
    final pieceLength = (pieces['pieceLength'] as num?)?.toInt() ?? 0;
    final bitfield = '${pieces['bitfield'] ?? ''}';
    final key = '$count|$pieceLength|$bitfield|${pieces['activePieces']}|${pieces['downloadingPieces']}';
    if (key == _cacheKey && _summary != null) return;
    _cacheKey = key;
    _have = decodePieceBitfield(bitfield, count);
    _active = parseActivePieces(pieces);
    _summary = summarizePieces(
      have: _have,
      active: _active,
      pieceLength: pieceLength,
    );
    _bucketKey = '';
  }

  List<PieceBucket> _bucketsFor(int columns) {
    if (_bucketKey == _cacheKey && _bucketColumns == columns) {
      return _buckets;
    }
    _bucketColumns = columns;
    _bucketKey = _cacheKey;
    _buckets = bucketPieces(have: _have, active: _active, columns: columns);
    return _buckets;
  }

  @override
  Widget build(BuildContext context) {
    _syncCache();
    final summary = _summary!;
    final count = _have.length;
    final colors = PieceMapColors.of(context);
    final theme = Theme.of(context);

    return Column(
      key: const Key('torrent-piece-map'),
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          summary.line,
          key: const Key('torrent-piece-map-summary'),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.bodySmall,
        ),
        const SizedBox(height: 6),
        LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth.isFinite
                ? constraints.maxWidth
                : 320.0;
            final columns = pieceMapColumnCount(width);
            final buckets = _bucketsFor(columns);
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                MouseRegion(
                  onExit: (_) => setState(() {
                    _hoverColumn = null;
                    _hoverText = null;
                  }),
                  onHover: (event) {
                    if (buckets.isEmpty || width <= 0) return;
                    final col = (event.localPosition.dx / width * buckets.length)
                        .floor()
                        .clamp(0, buckets.length - 1);
                    final text = pieceBucketTooltip(buckets[col]);
                    if (col != _hoverColumn || text != _hoverText) {
                      setState(() {
                        _hoverColumn = col;
                        _hoverText = text;
                      });
                    }
                  },
                  child: Tooltip(
                    message: _hoverText ?? summary.line,
                    waitDuration: const Duration(milliseconds: 80),
                    child: Container(
                      key: const Key('torrent-piece-map-bar'),
                      height: kPieceMapBarHeight,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: colors.border),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: RepaintBoundary(
                        child: CustomPaint(
                          painter: _PieceMapPainter(
                            buckets: buckets,
                            colors: colors,
                            hoverColumn: _hoverColumn,
                          ),
                          child: const SizedBox.expand(),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                _PieceMapTicks(count: count),
              ],
            );
          },
        ),
        if (_hoverText != null) ...[
          const SizedBox(height: 6),
          Text(
            _hoverText!,
            key: const Key('torrent-piece-map-hover'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall,
          ),
        ],
        const SizedBox(height: 6),
        Wrap(
          key: const Key('torrent-piece-map-legend'),
          spacing: 12,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            _LegendSwatch(color: colors.done, label: 'Done'),
            _LegendSwatch(
              color: Color.lerp(colors.missing, colors.done, 0.5)!,
              label: 'Partial',
            ),
            _LegendSwatch(color: colors.downloading, label: 'Downloading'),
            _LegendSwatch(color: colors.missing, label: 'Missing'),
          ],
        ),
      ],
    );
  }
}

class _PieceMapTicks extends StatelessWidget {
  const _PieceMapTicks({required this.count});
  final int count;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.labelSmall;
    if (count <= 0) {
      return Text('#0', style: style);
    }
    final last = count - 1;
    final mid = last ~/ 2;
    return Row(
      key: const Key('torrent-piece-map-ticks'),
      children: [
        Text('#0', style: style),
        Expanded(
          child: Text(
            '#${formatCount(mid)}',
            textAlign: TextAlign.center,
            style: style,
          ),
        ),
        Text('#${formatCount(last)}', style: style),
      ],
    );
  }
}

class _LegendSwatch extends StatelessWidget {
  const _LegendSwatch({required this.color, required this.label});
  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(2),
            border: Border.all(
              color: Theme.of(context).colorScheme.outlineVariant,
            ),
          ),
        ),
        const SizedBox(width: 4),
        Text(label, style: Theme.of(context).textTheme.labelSmall),
      ],
    );
  }
}

class _PieceMapPainter extends CustomPainter {
  _PieceMapPainter({
    required this.buckets,
    required this.colors,
    required this.hoverColumn,
  });

  final List<PieceBucket> buckets;
  final PieceMapColors colors;
  final int? hoverColumn;

  @override
  void paint(Canvas canvas, Size size) {
    final fill = Paint()..style = PaintingStyle.fill;
    fill.color = colors.missing;
    canvas.drawRect(Offset.zero & size, fill);
    if (buckets.isEmpty || size.width <= 0) return;
    final colWidth = size.width / buckets.length;
    for (var i = 0; i < buckets.length; i++) {
      fill.color = colors.bucketColor(buckets[i]);
      canvas.drawRect(
        Rect.fromLTWH(i * colWidth, 0, colWidth + 0.5, size.height),
        fill,
      );
    }
    final hover = hoverColumn;
    if (hover != null && hover >= 0 && hover < buckets.length) {
      fill.color = colors.hover;
      canvas.drawRect(
        Rect.fromLTWH(hover * colWidth, 0, math.max(colWidth, 1), size.height),
        fill,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _PieceMapPainter oldDelegate) {
    return oldDelegate.buckets != buckets ||
        oldDelegate.hoverColumn != hoverColumn ||
        oldDelegate.colors.done != colors.done;
  }
}
