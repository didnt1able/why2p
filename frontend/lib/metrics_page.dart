import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'app_controller.dart';
import 'contrast.dart';
import 'country_flag.dart';
import 'models.dart';
import 'peer_quality.dart';
import 'widgets.dart';
import 'world_map.dart';

class MetricsPage extends StatefulWidget {
  const MetricsPage({super.key, required this.controller});

  final AppController controller;

  @override
  State<MetricsPage> createState() => _MetricsPageState();
}

class _MetricsPageState extends State<MetricsPage> {
  bool _lifetime = false;
  String? _highlightCode;
  String _range = '24h';

  @override
  Widget build(BuildContext context) {
    final metrics = widget.controller.metrics;
    final countries = _lifetime ? metrics.countries : metrics.activeCountries;
    final countriesAvailable = _lifetime
        ? metrics.countriesAvailable
        : metrics.activeCountriesAvailable;
    final countriesReason = _lifetime
        ? metrics.countriesReason
        : metrics.activeCountriesReason;
    final countryTotal = _lifetime
        ? metrics.countryTotal
        : metrics.activeCountryTotal;
    final peerTotal = countries.fold<int>(0, (sum, item) => sum + item.count);

    return PageFrame(
      title: 'Metrics',
      subtitle:
          'Lifetime traffic, tunnel health, peer quality, and where peers connect from.',
      child: ListView(
        key: const Key('metrics-scroll'),
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              final wide = constraints.maxWidth >= 1100;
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
                _PeerPoolQualityCard(
                  summary: widget.controller.peerQuality.summary.available
                      ? widget.controller.peerQuality.summary
                      : metrics.peerQuality,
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
          PeerQualitySection(controller: widget.controller),
          const SizedBox(height: 16),
          LayoutBuilder(
            builder: (context, constraints) {
              final wide = constraints.maxWidth >= 860;
              final mapPanel = _MapPanel(
                countries: countries,
                available: countriesAvailable,
                reason: countriesReason,
                lifetime: _lifetime,
                highlightCode: _highlightCode,
                peerTotal: peerTotal,
                onLifetime: (value) => setState(() {
                  _lifetime = value;
                  _highlightCode = null;
                }),
                onHighlight: (code) => setState(() => _highlightCode = code),
              );
              final countriesPanel = _CountriesPanel(
                countries: countries,
                available: countriesAvailable,
                reason: countriesReason,
                countryTotal: countryTotal,
                highlightCode: _highlightCode,
                peerTotal: peerTotal,
                onHighlight: (code) => setState(() => _highlightCode = code),
              );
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
          const SizedBox(height: 16),
          _BandwidthCard(
            metrics: metrics,
            range: _range,
            onRange: (value) => setState(() => _range = value),
          ),
          const SizedBox(height: 16),
          LayoutBuilder(
            builder: (context, constraints) {
              final cards = [
                _TunnelHealthCard(metrics: metrics),
                _TransportMixCard(metrics: metrics),
                _UptimeCard(metrics: metrics),
              ];
              if (constraints.maxWidth >= 980) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (var i = 0; i < cards.length; i++) ...[
                      if (i > 0) const SizedBox(width: 12),
                      Expanded(child: cards[i]),
                    ],
                  ],
                );
              }
              if (constraints.maxWidth >= 640) {
                return Column(
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: cards[0]),
                        const SizedBox(width: 12),
                        Expanded(child: cards[1]),
                      ],
                    ),
                    const SizedBox(height: 12),
                    cards[2],
                  ],
                );
              }
              return Column(
                children: [
                  for (var i = 0; i < cards.length; i++) ...[
                    if (i > 0) const SizedBox(height: 12),
                    cards[i],
                  ],
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _PeerPoolQualityCard extends StatelessWidget {
  const _PeerPoolQualityCard({required this.summary});

  final PeerQualitySummary summary;

  @override
  Widget build(BuildContext context) {
    final ready = summary.available && summary.profiledPeers > 0;
    return Card(
      key: const Key('metric-peer-quality'),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Peer pool quality',
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 8),
            if (!ready)
              Text(
                summary.available ? 'Waiting' : 'Unavailable',
                style: Theme.of(context).textTheme.headlineSmall,
              )
            else
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    '${summary.score}',
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  const SizedBox(width: 6),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 2),
                    child: Text(
                      '/ 100',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    summary.rating,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      color: ContrastPalette.peerTier(
                        context,
                        summary.rating.toLowerCase(),
                      ),
                    ),
                  ),
                ],
              ),
          ],
        ),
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
  const _MapPanel({
    required this.countries,
    required this.available,
    required this.reason,
    required this.lifetime,
    required this.highlightCode,
    required this.peerTotal,
    required this.onLifetime,
    required this.onHighlight,
  });

  final List<CountryMetric> countries;
  final bool available;
  final String reason;
  final bool lifetime;
  final String? highlightCode;
  final int peerTotal;
  final ValueChanged<bool> onLifetime;
  final ValueChanged<String?> onHighlight;

  @override
  Widget build(BuildContext context) {
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Where router peers are',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        lifetime
                            ? 'Countries of routers you have connected to'
                            : 'Countries of routers connected right now',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                _SegmentedToggle(
                  leftKey: const Key('metrics-peers-active'),
                  rightKey: const Key('metrics-peers-lifetime'),
                  left: 'Active',
                  right: 'Lifetime',
                  rightSelected: lifetime,
                  onChanged: onLifetime,
                ),
              ],
            ),
            const SizedBox(height: 12),
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: available && countries.any((c) => c.mapped)
                    ? WorldPeerMap(
                        countries: countries,
                        highlightCode: highlightCode,
                        peerTotal: peerTotal,
                        onHighlight: onHighlight,
                      )
                    : WorldPeerMap(countries: const []),
              ),
            ),
            if (!available || countries.isEmpty) ...[
              const SizedBox(height: 8),
              Text(
                reason.isEmpty ? 'Country data is unavailable.' : reason,
                key: const Key('metrics-map-empty'),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _CountriesPanel extends StatefulWidget {
  const _CountriesPanel({
    required this.countries,
    required this.available,
    required this.reason,
    required this.countryTotal,
    required this.highlightCode,
    required this.peerTotal,
    required this.onHighlight,
  });

  final List<CountryMetric> countries;
  final bool available;
  final String reason;
  final int countryTotal;
  final String? highlightCode;
  final int peerTotal;
  final ValueChanged<String?> onHighlight;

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
    final countries = widget.countries;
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
              final selected = country.code == widget.highlightCode;
              final share = widget.peerTotal <= 0
                  ? 0
                  : ((country.count / widget.peerTotal) * 100).round();
              return MouseRegion(
                onEnter: (_) => widget.onHighlight(country.code),
                onExit: (_) => widget.onHighlight(null),
                child: InkWell(
                  onTap: () => widget.onHighlight(country.code),
                  child: Container(
                    key: Key('metrics-country-row-${country.code}'),
                    padding: const EdgeInsets.symmetric(
                      vertical: 7,
                      horizontal: 6,
                    ),
                    decoration: BoxDecoration(
                      color: selected
                          ? Theme.of(context).colorScheme.primary
                                .withValues(alpha: 0.10)
                          : null,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Row(
                      children: [
                        CountryFlag(code: country.code, name: country.name),
                        const SizedBox(width: 10),
                        Expanded(child: Text(country.name)),
                        Text(
                          selected
                              ? '${formatCount(country.count)} · $share%'
                              : formatCount(country.count),
                        ),
                      ],
                    ),
                  ),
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
                if (!widget.available || countries.isEmpty)
                  Text(
                    widget.reason.isEmpty
                        ? 'Country data is unavailable.'
                        : widget.reason,
                    key: const Key('metrics-countries-empty'),
                  )
                else ...[
                  if (fill)
                    Expanded(child: list)
                  else
                    SizedBox(height: 280, child: list),
                  const SizedBox(height: 8),
                  Text(
                    '${widget.countryTotal} ${widget.countryTotal == 1 ? 'country' : 'countries'} in total',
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

class _BandwidthCard extends StatelessWidget {
  const _BandwidthCard({
    required this.metrics,
    required this.range,
    required this.onRange,
  });

  final MetricsSnapshot metrics;
  final String range;
  final ValueChanged<String> onRange;

  List<BandwidthSample> get _samples {
    switch (range) {
      case '1h':
        return metrics.bandwidthHistory1h;
      case '7d':
        return metrics.bandwidthHistory7d;
      default:
        return metrics.bandwidthHistory24h;
    }
  }

  String get _emptyReason {
    if (_samples.length >= 2) return '';
    if (range != '1h') {
      return 'Not enough local samples yet for a $range chart.';
    }
    if (metrics.bandwidthHistoryReason.isNotEmpty) {
      return metrics.bandwidthHistoryReason;
    }
    return 'Collecting local bandwidth samples from the running router.';
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final samples = _samples;
    return Card(
      key: const Key('metrics-bandwidth-card'),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Bandwidth over time',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Download and upload speed, and how much traffic you relay',
                        style: Theme.of(context).textTheme.bodySmall
                            ?.copyWith(color: scheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
                Wrap(
                  spacing: 12,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    _LegendDot(
                      color: scheme.primary,
                      label: 'Download ${formatRate(metrics.downloadBps)}',
                    ),
                    _LegendDot(
                      color: scheme.tertiary,
                      label: 'Upload ${formatRate(metrics.uploadBps)}',
                    ),
                    _RangeToggle(range: range, onRange: onRange),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: 220,
              width: double.infinity,
              child: samples.length < 2
                  ? Center(
                      child: Text(
                        _emptyReason,
                        key: const Key('metrics-bandwidth-empty'),
                        textAlign: TextAlign.center,
                      ),
                    )
                  : CustomPaint(
                      painter: _BandwidthHistoryPainter(
                        samples: samples,
                        inbound: scheme.primary,
                        outbound: scheme.tertiary,
                        grid: scheme.outlineVariant,
                        label: scheme.onSurfaceVariant,
                      ),
                      child: const SizedBox.expand(),
                    ),
            ),
            const SizedBox(height: 16),
            _TrafficSplit(metrics: metrics),
          ],
        ),
      ),
    );
  }
}

class _TrafficSplit extends StatelessWidget {
  const _TrafficSplit({required this.metrics});

  final MetricsSnapshot metrics;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    if (!metrics.trafficSplitAvailable) {
      return Text(
        metrics.trafficSplitReason.isEmpty
            ? 'Traffic split is waiting for local router samples.'
            : metrics.trafficSplitReason,
        key: const Key('metrics-traffic-empty'),
        style: Theme.of(context).textTheme.bodySmall,
      );
    }
    final ownFlex = math.max(metrics.ownPercent, metrics.ownBytes > 0 ? 1 : 0);
    final transitFlex = math.max(
      metrics.transitPercent,
      metrics.transitBytes > 0 ? 1 : 0,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              'Traffic split',
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const SizedBox(width: 8),
            Text(
              metrics.trafficWindowLabel.isEmpty
                  ? 'Recorded local window'
                  : metrics.trafficWindowLabel,
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ],
        ),
        const SizedBox(height: 8),
        ClipRRect(
          borderRadius: BorderRadius.circular(99),
          child: SizedBox(
            height: 10,
            child: Row(
              children: [
                if (ownFlex > 0)
                  Expanded(
                    flex: ownFlex,
                    child: ColoredBox(color: scheme.primary),
                  ),
                if (transitFlex > 0)
                  Expanded(
                    flex: transitFlex,
                    child: ColoredBox(
                      color: scheme.primary.withValues(
                        alpha: ContrastPalette.faintGraphicAlpha(scheme, 0.28),
                      ),
                    ),
                  ),
                if (ownFlex == 0 && transitFlex == 0)
                  Expanded(
                    child: ColoredBox(color: scheme.surfaceContainerHighest),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 16,
          runSpacing: 6,
          children: [
            _LegendDot(
              color: scheme.primary,
              label:
                  'Received and sent ${metrics.ownPercent}% · ${formatBytes(metrics.ownBytes)}',
            ),
            _LegendDot(
              color: scheme.primary.withValues(
                alpha: ContrastPalette.faintGraphicAlpha(scheme, 0.35),
              ),
              label:
                  'Transit relayed ${metrics.transitPercent}% · ${formatBytes(metrics.transitBytes)}',
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          'Received and sent are i2pd transport bytes. Transit relayed is i2pd transit transmitted bytes.',
          style: Theme.of(context).textTheme.bodySmall
              ?.copyWith(color: scheme.onSurfaceVariant),
        ),
      ],
    );
  }
}

class _TunnelHealthCard extends StatelessWidget {
  const _TunnelHealthCard({required this.metrics});

  final MetricsSnapshot metrics;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      key: const Key('metrics-tunnel-health'),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Tunnel health',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                if (metrics.tunnelHealthAvailable &&
                    metrics.tunnelHealthLabel.isNotEmpty)
                  _StatusPill(label: metrics.tunnelHealthLabel),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'Share of tunnel builds that succeeded',
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 12),
            if (!metrics.tunnelHealthAvailable)
              Text(
                metrics.tunnelHealthReason.isEmpty
                    ? 'Tunnel health needs a running router.'
                    : metrics.tunnelHealthReason,
                key: const Key('metrics-tunnel-empty'),
              )
            else ...[
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    '${metrics.tunnelSuccessRate}%',
                    style: Theme.of(context).textTheme.headlineMedium,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: SizedBox(
                      height: 42,
                      child: metrics.tunnelSuccessTrend.length < 2
                          ? Align(
                              alignment: Alignment.centerLeft,
                              child: Text(
                                'Trend appears after more local samples.',
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            )
                          : CustomPaint(
                              painter: _SparklinePainter(
                                values: [
                                  for (final point
                                      in metrics.tunnelSuccessTrend)
                                    point.value.toDouble(),
                                ],
                                color: scheme.primary,
                              ),
                            ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  _MiniStat(
                    label: 'Inbound',
                    value: '${metrics.inboundTunnels}',
                  ),
                  _MiniStat(
                    label: 'Outbound',
                    value: '${metrics.outboundTunnels}',
                  ),
                  _MiniStat(
                    label: 'Transit',
                    value: formatCount(metrics.transitTunnels),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                'Active tunnels right now',
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _TransportMixCard extends StatelessWidget {
  const _TransportMixCard({required this.metrics});

  final MetricsSnapshot metrics;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      key: const Key('metrics-transport-mix'),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Transport mix',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 4),
            Text(
              metrics.transportMixAvailable
                  ? 'How your ${metrics.connectedPeers} connected peers reach you'
                  : 'How currently connected peers reach you',
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 12),
            if (!metrics.transportMixAvailable)
              Text(
                metrics.transportMixReason.isEmpty
                    ? 'Transport mix is unavailable.'
                    : metrics.transportMixReason,
                key: const Key('metrics-transport-empty'),
              )
            else ...[
              _MixBar(
                title: 'Transport protocol',
                leftLabel: 'NTCP2',
                rightLabel: 'SSU2',
                leftCount: metrics.ntcp2Peers,
                rightCount: metrics.ssu2Peers,
                leftColor: scheme.primary,
                rightColor: scheme.primary.withValues(
                  alpha: ContrastPalette.faintGraphicAlpha(scheme, 0.35),
                ),
              ),
              const SizedBox(height: 14),
              _MixBar(
                title: 'Address family',
                leftLabel: 'IPv4',
                rightLabel: 'IPv6',
                leftCount: metrics.ipv4Peers,
                rightCount: metrics.ipv6Peers,
                leftColor: scheme.tertiary,
                rightColor: scheme.tertiary.withValues(
                  alpha: ContrastPalette.faintGraphicAlpha(scheme, 0.35),
                ),
              ),
              if (metrics.transportMixReason.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  metrics.transportMixReason,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

class _UptimeCard extends StatelessWidget {
  const _UptimeCard({required this.metrics});

  final MetricsSnapshot metrics;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final reachable = metrics.reachableLabel.isEmpty
        ? (metrics.reachableOk ? 'OK' : '')
        : metrics.reachableLabel;
    return Card(
      key: const Key('metrics-uptime-card'),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Uptime & NetDB',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                if (metrics.uptimeAvailable && reachable.isNotEmpty)
                  _StatusPill(label: 'Reachable · $reachable'),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'How long your router stays up and what it knows',
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                _MiniStat(
                  label: 'Current uptime',
                  value: metrics.uptimeAvailable
                      ? formatUptime(metrics.uptimeMs)
                      : '—',
                ),
                _MiniStat(
                  label: 'Longest streak',
                  value: metrics.longestUptimeAvailable
                      ? formatUptimeLong(metrics.longestUptimeMs)
                      : '—',
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                _MiniStat(
                  label: 'Known routers',
                  value: metrics.knownRoutersAvailable
                      ? formatCount(metrics.knownRouters)
                      : '—',
                ),
                _MiniStat(
                  label: 'Floodfills',
                  value: metrics.floodfillsAvailable
                      ? formatCount(metrics.floodfills)
                      : '—',
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (!metrics.reachableHistoryAvailable)
              Text(
                metrics.reachableHistoryReason.isEmpty
                    ? 'Reachable history starts after the router reports network status.'
                    : metrics.reachableHistoryReason,
                key: const Key('metrics-reachable-empty'),
                style: Theme.of(context).textTheme.bodySmall,
              )
            else ...[
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Time reachable (OK)',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                  Text(
                    '${metrics.reachableOkPercent.round()}% of ${metrics.reachableHistoryLabel.isEmpty ? 'recorded history' : metrics.reachableHistoryLabel.toLowerCase()}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
              const SizedBox(height: 6),
              ClipRRect(
                borderRadius: BorderRadius.circular(99),
                child: LinearProgressIndicator(
                  minHeight: 8,
                  value: (metrics.reachableOkPercent / 100).clamp(0, 1),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _MixBar extends StatelessWidget {
  const _MixBar({
    required this.title,
    required this.leftLabel,
    required this.rightLabel,
    required this.leftCount,
    required this.rightCount,
    required this.leftColor,
    required this.rightColor,
  });

  final String title;
  final String leftLabel;
  final String rightLabel;
  final int leftCount;
  final int rightCount;
  final Color leftColor;
  final Color rightColor;

  @override
  Widget build(BuildContext context) {
    final total = leftCount + rightCount;
    final leftPct = total == 0 ? 0 : ((leftCount / total) * 100).round();
    final rightPct = total == 0 ? 0 : 100 - leftPct;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(child: Text(title)),
            Text(
              '$leftLabel · $rightLabel',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(99),
          child: SizedBox(
            height: 10,
            child: Row(
              children: [
                if (leftCount > 0)
                  Expanded(
                    flex: leftCount,
                    child: ColoredBox(color: leftColor),
                  ),
                if (rightCount > 0)
                  Expanded(
                    flex: rightCount,
                    child: ColoredBox(color: rightColor),
                  ),
                if (total == 0)
                  Expanded(
                    child: ColoredBox(
                      color: Theme.of(context)
                          .colorScheme
                          .surfaceContainerHighest,
                    ),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          '$leftLabel $leftPct% · $leftCount peers    $rightLabel $rightPct% · $rightCount peers',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }
}

class _MiniStat extends StatelessWidget {
  const _MiniStat({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 2),
          Text(value, style: Theme.of(context).textTheme.titleMedium),
        ],
      ),
    );
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: scheme.primary.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(99),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelMedium
            ?.copyWith(color: scheme.primary),
      ),
    );
  }
}

class _LegendDot extends StatelessWidget {
  const _LegendDot({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Text(label, style: Theme.of(context).textTheme.bodySmall),
      ],
    );
  }
}

class _SegmentedToggle extends StatelessWidget {
  const _SegmentedToggle({
    required this.leftKey,
    required this.rightKey,
    required this.left,
    required this.right,
    required this.rightSelected,
    required this.onChanged,
  });

  final Key leftKey;
  final Key rightKey;
  final String left;
  final String right;
  final bool rightSelected;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(99),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _ToggleChip(
            key: leftKey,
            label: left,
            selected: !rightSelected,
            onTap: () => onChanged(false),
          ),
          _ToggleChip(
            key: rightKey,
            label: right,
            selected: rightSelected,
            onTap: () => onChanged(true),
          ),
        ],
      ),
    );
  }
}

class _RangeToggle extends StatelessWidget {
  const _RangeToggle({required this.range, required this.onRange});

  final String range;
  final ValueChanged<String> onRange;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(99),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final value in ['1h', '24h', '7d'])
            _ToggleChip(
              key: Key('metrics-range-$value'),
              label: value,
              selected: range == value,
              onTap: () => onRange(value),
            ),
        ],
      ),
    );
  }
}

class _ToggleChip extends StatelessWidget {
  const _ToggleChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(99),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? scheme.surface : Colors.transparent,
          borderRadius: BorderRadius.circular(99),
        ),
        child: Text(
          label,
          style: Theme.of(context).textTheme.labelMedium?.copyWith(
            color: selected ? scheme.onSurface : scheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

class _BandwidthHistoryPainter extends CustomPainter {
  _BandwidthHistoryPainter({
    required this.samples,
    required this.inbound,
    required this.outbound,
    required this.grid,
    required this.label,
  });

  final List<BandwidthSample> samples;
  final Color inbound;
  final Color outbound;
  final Color grid;
  final Color label;

  @override
  void paint(Canvas canvas, Size size) {
    const left = 36.0;
    const bottom = 22.0;
    final chart = Rect.fromLTWH(
      left,
      8,
      size.width - left - 8,
      size.height - bottom - 8,
    );
    var maxV = 1.0;
    for (final sample in samples) {
      maxV = math.max(maxV, math.max(sample.inboundBps, sample.outboundBps));
    }
    final gridPaint = Paint()
      ..color = grid
      ..strokeWidth = 1;
    final textStyle = TextStyle(color: label, fontSize: 10);
    for (var i = 0; i <= 4; i++) {
      final y = chart.bottom - chart.height * i / 4;
      canvas.drawLine(Offset(chart.left, y), Offset(chart.right, y), gridPaint);
      final kb = (maxV * i / 4) / 1024;
      final tp = TextPainter(
        text: TextSpan(
          text: kb >= 10 ? kb.toStringAsFixed(0) : kb.toStringAsFixed(1),
          style: textStyle,
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(0, y - tp.height / 2));
    }
    Path pathFor(double Function(BandwidthSample s) pick) {
      final path = Path();
      for (var i = 0; i < samples.length; i++) {
        final x = chart.left + chart.width * i / (samples.length - 1);
        final y = chart.bottom - (pick(samples[i]) / maxV) * chart.height;
        if (i == 0) {
          path.moveTo(x, y);
        } else {
          path.lineTo(x, y);
        }
      }
      return path;
    }

    void fill(Path line, Color color) {
      final fillPath = Path.from(line)
        ..lineTo(chart.right, chart.bottom)
        ..lineTo(chart.left, chart.bottom)
        ..close();
      canvas.drawPath(fillPath, Paint()..color = color.withValues(alpha: 0.16));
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

    final first = DateTime.fromMillisecondsSinceEpoch(samples.first.t * 1000)
        .toLocal();
    final last = DateTime.fromMillisecondsSinceEpoch(samples.last.t * 1000)
        .toLocal();
    String stamp(DateTime time) =>
        '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';
    final start = TextPainter(
      text: TextSpan(text: stamp(first), style: textStyle),
      textDirection: TextDirection.ltr,
    )..layout();
    final end = TextPainter(
      text: TextSpan(text: stamp(last), style: textStyle),
      textDirection: TextDirection.ltr,
    )..layout();
    start.paint(canvas, Offset(chart.left, chart.bottom + 4));
    end.paint(canvas, Offset(chart.right - end.width, chart.bottom + 4));
  }

  @override
  bool shouldRepaint(covariant _BandwidthHistoryPainter oldDelegate) => true;
}

class _SparklinePainter extends CustomPainter {
  _SparklinePainter({required this.values, required this.color});

  final List<double> values;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (values.length < 2) return;
    var maxV = 1.0;
    var minV = values.first;
    for (final value in values) {
      maxV = math.max(maxV, value);
      minV = math.min(minV, value);
    }
    final span = math.max(1.0, maxV - minV);
    final path = Path();
    for (var i = 0; i < values.length; i++) {
      final x = size.width * i / (values.length - 1);
      final y =
          size.height - ((values[i] - minV) / span) * (size.height - 4) - 2;
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
  }

  @override
  bool shouldRepaint(covariant _SparklinePainter oldDelegate) => true;
}
