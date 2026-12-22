import 'package:material_ui/material_ui.dart';

import 'app_controller.dart';
import 'country_flag.dart';
import 'models.dart';
import 'widgets.dart';
import 'world_map.dart';

class MetricsPage extends StatelessWidget {
  const MetricsPage({super.key, required this.controller});

  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final metrics = controller.metrics;
    return PageFrame(
      title: 'Metrics',
      child: ListView(
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              final wide = constraints.maxWidth >= 860;
              final cards = [
                _MetricCard(
                  key: const Key('metric-downloaded'),
                  label: 'Downloaded',
                  value: metrics.downloadedAvailable
                      ? formatBytes(metrics.downloadedBytes)
                      : 'Unavailable',
                ),
                _MetricCard(
                  key: const Key('metric-uploaded'),
                  label: 'Uploaded',
                  value: metrics.uploadedAvailable
                      ? formatBytes(metrics.uploadedBytes)
                      : 'Unavailable',
                ),
                _MetricCard(
                  key: const Key('metric-bandwidth'),
                  label: 'Bandwidth',
                  value: metrics.bandwidthAvailable
                      ? formatBytes(metrics.bandwidthBytes)
                      : 'Unavailable',
                ),
                _MetricCard(
                  key: const Key('metric-peers'),
                  label: 'Lifetime peers',
                  value: metrics.lifetimePeersAvailable
                      ? formatCount(metrics.lifetimePeers)
                      : 'Unavailable',
                ),
              ];
              if (!wide) {
                return Column(
                  children: [
                    for (var i = 0; i < cards.length; i++) ...[
                      if (i > 0) const SizedBox(height: 12),
                      cards[i],
                    ],
                  ],
                );
              }
              return Row(
                children: [
                  for (var i = 0; i < cards.length; i++) ...[
                    if (i > 0) const SizedBox(width: 12),
                    Expanded(child: cards[i]),
                  ],
                ],
              );
            },
          ),
          const SizedBox(height: 16),
          LayoutBuilder(
            builder: (context, constraints) {
              final wide = constraints.maxWidth >= 860;
              final mapPanel = _MapPanel(metrics: metrics);
              final countriesPanel = _CountriesPanel(metrics: metrics);
              if (!wide) {
                return Column(
                  children: [
                    SizedBox(height: 320, child: mapPanel),
                    const SizedBox(height: 16),
                    countriesPanel,
                  ],
                );
              }
              return SizedBox(
                height: 420,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(flex: 3, child: SizedBox.expand(child: mapPanel)),
                    const SizedBox(width: 16),
                    Expanded(
                      flex: 2,
                      child: SizedBox.expand(child: countriesPanel),
                    ),
                  ],
                ),
              );
            },
          ),
          if (metrics.attribution.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
              metrics.attribution,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ],
      ),
    );
  }
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({super.key, required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 8),
            Text(value, style: Theme.of(context).textTheme.headlineSmall),
          ],
        ),
      ),
    );
  }
}

class _MapPanel extends StatelessWidget {
  const _MapPanel({required this.metrics});

  final MetricsSnapshot metrics;

  @override
  Widget build(BuildContext context) {
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Where router peers are',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 4),
            Text(
              'Countries of routers you have connected to',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 12),
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: WorldPeerMap(countries: metrics.countries),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CountriesPanel extends StatefulWidget {
  const _CountriesPanel({required this.metrics});

  final MetricsSnapshot metrics;

  @override
  State<_CountriesPanel> createState() => _CountriesPanelState();
}

class _CountriesPanelState extends State<_CountriesPanel> {
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final metrics = widget.metrics;
    final countries = metrics.countries;
    return LayoutBuilder(
      builder: (context, constraints) {
        final fill = constraints.maxHeight.isFinite;
        final list = Scrollbar(
          controller: _scroll,
          thumbVisibility: countries.length > 7,
          child: ListView.builder(
            key: const Key('metrics-countries-list'),
            controller: _scroll,
            primary: false,
            padding: const EdgeInsets.only(right: 14),
            itemCount: countries.length,
            itemBuilder: (context, index) {
              final country = countries[index];
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 7),
                child: Row(
                  children: [
                    CountryFlag(code: country.code, name: country.name),
                    const SizedBox(width: 10),
                    Expanded(child: Text(country.name)),
                    Text(formatCount(country.count)),
                  ],
                ),
              );
            },
          ),
        );
        return Card(
          clipBehavior: Clip.antiAlias,
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              mainAxisSize: fill ? MainAxisSize.max : MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Top countries',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 12),
                if (!metrics.countriesAvailable || countries.isEmpty)
                  Text(
                    metrics.countriesReason.isEmpty
                        ? 'Country data is unavailable.'
                        : metrics.countriesReason,
                    key: const Key('metrics-countries-empty'),
                  )
                else ...[
                  if (fill)
                    Expanded(child: list)
                  else
                    SizedBox(height: 280, child: list),
                  const SizedBox(height: 8),
                  Text(
                    '${metrics.countryTotal} ${metrics.countryTotal == 1 ? 'country' : 'countries'} in total',
                    key: const Key('metrics-country-total'),
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}
