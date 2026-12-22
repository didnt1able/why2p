import 'package:material_ui/material_ui.dart';

import 'models.dart';
import 'world_land.dart';

class WorldPeerMap extends StatelessWidget {
  const WorldPeerMap({super.key, required this.countries});

  final List<CountryMetric> countries;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return CustomPaint(
      painter: _WorldMapPainter(
        countries: countries,
        ocean: scheme.surfaceContainerHighest,
        land: scheme.primary.withValues(alpha: 0.28),
        border: scheme.primary.withValues(alpha: 0.18),
        marker: scheme.primary,
      ),
      child: const SizedBox.expand(),
    );
  }
}

class _WorldMapPainter extends CustomPainter {
  _WorldMapPainter({
    required this.countries,
    required this.ocean,
    required this.land,
    required this.border,
    required this.marker,
  });

  final List<CountryMetric> countries;
  final Color ocean;
  final Color land;
  final Color border;
  final Color marker;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(14)),
      Paint()..color = ocean,
    );

    final landPaint = Paint()
      ..color = land
      ..style = PaintingStyle.fill;
    final borderPaint = Paint()
      ..color = border
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.6;

    for (final ring in worldLandRings) {
      final path = Path();
      var started = false;
      Offset? previous;
      for (final point in ring) {
        final offset = _project(point[0], point[1], size);
        if (!started ||
            (previous != null &&
                (offset.dx - previous.dx).abs() > size.width / 2)) {
          path.moveTo(offset.dx, offset.dy);
          started = true;
        } else {
          path.lineTo(offset.dx, offset.dy);
        }
        previous = offset;
      }
      path.close();
      canvas.drawPath(path, landPaint);
      canvas.drawPath(path, borderPaint);
    }

    final markerPaint = Paint()..color = marker;
    for (final country in countries) {
      if (!country.mapped) continue;
      final offset = _project(country.lat, country.lon, size);
      canvas.drawCircle(offset, 4.2, markerPaint);
    }
  }

  Offset _project(double lat, double lon, Size size) {
    final x = ((lon + 180) / 360) * size.width;
    final y = ((90 - lat) / 180) * size.height;
    return Offset(x.clamp(0, size.width), y.clamp(0, size.height));
  }

  @override
  bool shouldRepaint(covariant _WorldMapPainter oldDelegate) {
    return oldDelegate.countries != countries ||
        oldDelegate.ocean != ocean ||
        oldDelegate.land != land ||
        oldDelegate.marker != marker;
  }
}
