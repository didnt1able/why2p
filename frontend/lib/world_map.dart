import 'package:material_ui/material_ui.dart';

import 'contrast.dart';
import 'models.dart';
import 'world_land.dart';

class WorldPeerMap extends StatefulWidget {
  const WorldPeerMap({
    super.key,
    required this.countries,
    this.highlightCode,
    this.peerTotal = 0,
    this.onHighlight,
  });

  final List<CountryMetric> countries;
  final String? highlightCode;
  final int peerTotal;
  final ValueChanged<String?>? onHighlight;

  @override
  State<WorldPeerMap> createState() => _WorldPeerMapState();
}

class _WorldPeerMapState extends State<WorldPeerMap> {
  String? _hoverCode;

  String? get _activeCode => widget.highlightCode ?? _hoverCode;

  CountryMetric? _countryAt(Offset local, Size size) {
    CountryMetric? nearest;
    var best = 14.0;
    for (final country in widget.countries) {
      if (!country.mapped) continue;
      final offset = projectCountry(country.lat, country.lon, size);
      final distance = (offset - local).distance;
      if (distance <= best) {
        best = distance;
        nearest = country;
      }
    }
    return nearest;
  }

  void _setHover(String? code) {
    if (_hoverCode == code) return;
    setState(() => _hoverCode = code);
    widget.onHighlight?.call(code);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = Size(constraints.maxWidth, constraints.maxHeight);
        CountryMetric? active;
        for (final country in widget.countries) {
          if (country.code == _activeCode) {
            active = country;
            break;
          }
        }
        return MouseRegion(
          onHover: (event) {
            final country = _countryAt(event.localPosition, size);
            _setHover(country?.code);
          },
          onExit: (_) => _setHover(null),
          child: GestureDetector(
            onTapDown: (details) {
              final country = _countryAt(details.localPosition, size);
              widget.onHighlight?.call(country?.code);
              setState(() => _hoverCode = country?.code);
            },
            child: Stack(
              children: [
                CustomPaint(
                  painter: _WorldMapPainter(
                    countries: widget.countries,
                    highlightCode: _activeCode,
                    ocean: scheme.surfaceContainerHighest,
                    land: scheme.primary.withValues(
                      alpha: ContrastPalette.mapLandAlpha(scheme),
                    ),
                    border: scheme.primary.withValues(
                      alpha: ContrastPalette.mapBorderAlpha(scheme),
                    ),
                    marker: scheme.primary,
                    highlight: scheme.primary,
                  ),
                  child: const SizedBox.expand(),
                ),
                if (active != null && active.mapped)
                  _CountryTooltip(
                    country: active,
                    peerTotal: widget.peerTotal,
                    mapSize: size,
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _CountryTooltip extends StatelessWidget {
  const _CountryTooltip({
    required this.country,
    required this.peerTotal,
    required this.mapSize,
  });

  final CountryMetric country;
  final int peerTotal;
  final Size mapSize;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final offset = projectCountry(country.lat, country.lon, mapSize);
    final share = peerTotal <= 0
        ? 0
        : ((country.count / peerTotal) * 100).round();
    final left = (offset.dx - 70).clamp(8.0, mapSize.width - 168);
    final top = (offset.dy - 42).clamp(8.0, mapSize.height - 40);
    return Positioned(
      left: left,
      top: top,
      child: IgnorePointer(
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: scheme.inverseSurface,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            child: Text(
              '${country.name} · ${country.count} ${country.count == 1 ? 'peer' : 'peers'} ($share%)',
              key: const Key('metrics-country-tooltip'),
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: scheme.onInverseSurface),
            ),
          ),
        ),
      ),
    );
  }
}

Size? _landCacheSize;
Path? _landCachePath;

Path _landPath(Size size) {
  if (_landCachePath != null && _landCacheSize == size) {
    return _landCachePath!;
  }
  final path = Path();
  for (final ring in worldLandRings) {
    var started = false;
    Offset? previous;
    for (final point in ring) {
      final offset = projectCountry(point[0], point[1], size);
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
  }
  _landCacheSize = size;
  _landCachePath = path;
  return path;
}

class _WorldMapPainter extends CustomPainter {
  _WorldMapPainter({
    required this.countries,
    required this.highlightCode,
    required this.ocean,
    required this.land,
    required this.border,
    required this.marker,
    required this.highlight,
  });

  final List<CountryMetric> countries;
  final String? highlightCode;
  final Color ocean;
  final Color land;
  final Color border;
  final Color marker;
  final Color highlight;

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

    final path = _landPath(size);
    canvas.drawPath(path, landPaint);
    canvas.drawPath(path, borderPaint);

    for (final country in countries) {
      if (!country.mapped) continue;
      final offset = projectCountry(country.lat, country.lon, size);
      final selected = country.code == highlightCode;
      canvas.drawCircle(
        offset,
        selected ? 6.4 : 4.2,
        Paint()..color = selected ? highlight : marker,
      );
      if (selected) {
        canvas.drawCircle(
          offset,
          10,
          Paint()
            ..color = highlight.withValues(alpha: 0.28)
            ..style = PaintingStyle.fill,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _WorldMapPainter oldDelegate) {
    return oldDelegate.countries != countries ||
        oldDelegate.highlightCode != highlightCode ||
        oldDelegate.ocean != ocean ||
        oldDelegate.land != land ||
        oldDelegate.marker != marker;
  }
}

Offset projectCountry(double lat, double lon, Size size) {
  final x = ((lon + 180) / 360) * size.width;
  final y = ((90 - lat) / 180) * size.height;
  return Offset(x.clamp(0, size.width), y.clamp(0, size.height));
}
