import 'package:material_ui/material_ui.dart';

/// Local flag artwork for a Metrics country row.
///
/// Flags are bundled with the app. Nothing is fetched from the network.
class CountryFlag extends StatelessWidget {
  const CountryFlag({super.key, required this.code, this.name = ''});

  final String code;
  final String name;

  static const double width = 22;
  static const double height = 16;

  static final _iso = RegExp(r'^[a-z]{2}$');

  /// Asset path for a two-letter country code, or null when there is no flag.
  static String? assetFor(String code) {
    final iso = code.trim().toLowerCase();
    if (!_iso.hasMatch(iso) || iso == 'zz') {
      return null;
    }
    return 'assets/flags/$iso.png';
  }

  @override
  Widget build(BuildContext context) {
    final asset = assetFor(code);
    final label = name.trim().isEmpty ? code : name.trim();
    final fallback = _FlagFallback(code: code, label: label);
    if (asset == null) {
      return fallback;
    }
    return Semantics(
      label: '$label flag',
      image: true,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(2),
        child: Image.asset(
          asset,
          key: Key('metrics-country-flag-${code.trim().toUpperCase()}'),
          width: width,
          height: height,
          fit: BoxFit.cover,
          filterQuality: FilterQuality.medium,
          errorBuilder: (context, error, stackTrace) => fallback,
        ),
      ),
    );
  }
}

class _FlagFallback extends StatelessWidget {
  const _FlagFallback({required this.code, required this.label});

  final String code;
  final String label;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      label: '$label flag unavailable',
      child: Container(
        key: Key('metrics-country-flag-${code.trim().toUpperCase()}'),
        width: CountryFlag.width,
        height: CountryFlag.height,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(2),
          border: Border.all(color: scheme.outlineVariant),
        ),
        child: Icon(Icons.public, size: 12, color: scheme.onSurfaceVariant),
      ),
    );
  }
}
