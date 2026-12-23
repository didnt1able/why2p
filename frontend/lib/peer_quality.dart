import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'app_controller.dart';
import 'contrast.dart';
import 'country_flag.dart';
import 'models.dart';
import 'widgets.dart';

class PeerQualitySection extends StatefulWidget {
  const PeerQualitySection({super.key, required this.controller});

  final AppController controller;

  @override
  State<PeerQualitySection> createState() => _PeerQualitySectionState();
}

class _PeerQualitySectionState extends State<PeerQualitySection> {
  final _search = TextEditingController();
  String _tier = 'all';
  String _transport = 'all';
  String _sort = 'score';
  bool _sortAsc = false;
  bool _clearing = false;
  int _page = 1;
  int _pageSize = 10;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  PeerQualitySnapshot get _quality => widget.controller.peerQuality;

  List<PeerQualityPeer> get _visible {
    final query = _search.text.trim().toLowerCase();
    final peers = [
      for (final peer in _quality.peers)
        if (_matches(peer, query)) peer,
    ];
    peers.sort((a, b) {
      final cmp = switch (_sort) {
        'ident' => a.identHash.compareTo(b.identHash),
        'country' => a.country.compareTo(b.country),
        'transport' => a.transport.compareTo(b.transport),
        'tunnel' => a.tunnelAcceptanceRate.compareTo(b.tunnelAcceptanceRate),
        'usage' => a.taken.compareTo(b.taken),
        'connected' => (a.connected ? 1 : 0).compareTo(b.connected ? 1 : 0),
        'unreachable' => a.lastUnreachable.compareTo(b.lastUnreachable),
        'traffic' => (a.rxBytes + a.txBytes).compareTo(b.rxBytes + b.txBytes),
        _ => a.score.compareTo(b.score),
      };
      return _sortAsc ? cmp : -cmp;
    });
    return peers;
  }

  bool _matches(PeerQualityPeer peer, String query) {
    if (_tier != 'all' && peer.tier != _tier) return false;
    if (_transport == 'active' && !peer.active) return false;
    if (_transport == 'ntcp2' && peer.transport.toUpperCase() != 'NTCP2') {
      return false;
    }
    if (_transport == 'ssu2' && peer.transport.toUpperCase() != 'SSU2') {
      return false;
    }
    if (query.isEmpty) return true;
    return peer.identHash.toLowerCase().contains(query) ||
        peer.identShort.toLowerCase().contains(query) ||
        peer.country.toLowerCase().contains(query) ||
        peer.countryName.toLowerCase().contains(query);
  }

  Future<void> _refresh() async {
    await widget.controller.refreshPeerQuality();
  }

  Future<void> _clearStale() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        key: const Key('peer-quality-clear-dialog'),
        title: const Text('Clear stale profiles?'),
        content: const Text(
          'This removes i2pd peerProfiles files that have not been updated in 36 hours. Current profiles stay in place.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const Key('peer-quality-clear-confirm'),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Clear stale profiles'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _clearing = true);
    try {
      final removed = await widget.controller.clearStalePeerProfiles();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            removed == 1
                ? 'Removed 1 stale profile.'
                : 'Removed $removed stale profiles.',
          ),
        ),
      );
    } catch (err) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not clear stale profiles: $err')),
      );
    } finally {
      if (mounted) setState(() => _clearing = false);
    }
  }

  void _toggleSort(String column) {
    setState(() {
      if (_sort == column) {
        _sortAsc = !_sortAsc;
      } else {
        _sort = column;
        _sortAsc = column == 'ident' || column == 'country';
      }
      _page = 1;
    });
  }

  int _pageCount(int total) {
    if (total <= 0) return 1;
    return (total + _pageSize - 1) ~/ _pageSize;
  }

  void _clampPage(int total) {
    final pages = _pageCount(total);
    final clamped = _page < 1 ? 1 : (_page > pages ? pages : _page);
    if (clamped == _page) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final latest = _pageCount(_visible.length);
      final next = _page < 1 ? 1 : (_page > latest ? latest : _page);
      if (next != _page) setState(() => _page = next);
    });
  }

  @override
  Widget build(BuildContext context) {
    final quality = _quality;
    final summary = quality.summary;
    final empty = summary.profiledPeers == 0 && quality.peers.isEmpty;
    final visible = _visible;
    _clampPage(visible.length);
    final pages = _pageCount(visible.length);
    final page = _page < 1 ? 1 : (_page > pages ? pages : _page);
    final start = visible.isEmpty ? 0 : (page - 1) * _pageSize;
    final end = visible.isEmpty
        ? 0
        : math.min(start + _pageSize, visible.length);
    final pagePeers = visible.isEmpty
        ? const <PeerQualityPeer>[]
        : visible.sublist(start, end);
    return Column(
      children: [
        _PeerQualitySummaryCard(
          summary: summary,
          empty: empty,
          clearing: _clearing,
          onRefresh: _refresh,
          onClearStale: _clearStale,
        ),
        const SizedBox(height: 16),
        _ProfiledPeersCard(
          summary: summary,
          peers: pagePeers,
          matchCount: visible.length,
          empty: empty,
          search: _search,
          tier: _tier,
          transport: _transport,
          sort: _sort,
          sortAsc: _sortAsc,
          page: page,
          pageSize: _pageSize,
          pageCount: pages,
          rangeStart: visible.isEmpty ? 0 : start + 1,
          rangeEnd: end,
          onSearch: (_) => setState(() {
            _page = 1;
          }),
          onTier: (value) => setState(() {
            _tier = value;
            _page = 1;
          }),
          onTransport: (value) => setState(() {
            _transport = value;
            _page = 1;
          }),
          onSort: _toggleSort,
          onPageSize: (value) => setState(() {
            _pageSize = value;
            _page = 1;
          }),
          onPrev: page > 1 ? () => setState(() => _page = page - 1) : null,
          onNext: page < pages ? () => setState(() => _page = page + 1) : null,
        ),
      ],
    );
  }
}

class _PeerQualitySummaryCard extends StatelessWidget {
  const _PeerQualitySummaryCard({
    required this.summary,
    required this.empty,
    required this.clearing,
    required this.onRefresh,
    required this.onClearStale,
  });

  final PeerQualitySummary summary;
  final bool empty;
  final bool clearing;
  final VoidCallback onRefresh;
  final VoidCallback onClearStale;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      key: const Key('peer-quality-card'),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              alignment: WrapAlignment.spaceBetween,
              children: [
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  children: [
                    Text(
                      'Peer Quality',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    Text(
                      empty
                          ? 'From i2pd peer profiles'
                          : 'From i2pd peer profiles · ${formatCount(summary.profiledPeers)} profiled peers · ${formatCount(summary.activeSessions)} active sessions',
                      style: Theme.of(context).textTheme.bodySmall
                          ?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                  ],
                ),
                Wrap(
                  spacing: 4,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    TextButton.icon(
                      key: const Key('peer-quality-refresh'),
                      onPressed: onRefresh,
                      icon: const Icon(Icons.refresh, size: 18),
                      label: const Text('Refresh'),
                    ),
                    OutlinedButton.icon(
                      key: const Key('peer-quality-clear-stale'),
                      onPressed: clearing ? null : onClearStale,
                      icon: const Icon(Icons.bolt, size: 18),
                      label: const Text('Clear stale profiles'),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 16),
            if (empty)
              Text(
                summary.reason.isEmpty
                    ? 'Peer profiles appear after i2pd builds tunnels and writes peerProfiles/.'
                    : summary.reason,
                key: const Key('peer-quality-empty'),
              )
            else
              LayoutBuilder(
                builder: (context, constraints) {
                  final stacked = constraints.maxWidth < 760;
                  final rating = _PoolRating(summary: summary);
                  final tiers = _QualityTiers(summary: summary);
                  final tunnels = _TunnelAcceptance(summary: summary);
                  if (stacked) {
                    return Column(
                      children: [
                        rating,
                        const SizedBox(height: 16),
                        tiers,
                        const SizedBox(height: 16),
                        tunnels,
                      ],
                    );
                  }
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(flex: 3, child: rating),
                      const SizedBox(width: 18),
                      Expanded(flex: 4, child: tiers),
                      const SizedBox(width: 18),
                      Expanded(flex: 3, child: tunnels),
                    ],
                  );
                },
              ),
          ],
        ),
      ),
    );
  }
}

class _PoolRating extends StatelessWidget {
  const _PoolRating({required this.summary});

  final PeerQualitySummary summary;

  @override
  Widget build(BuildContext context) {
    final color = ContrastPalette.peerTier(
      context,
      summary.rating.toLowerCase() == 'good'
          ? 'good'
          : summary.rating.toLowerCase() == 'fair'
          ? 'fair'
          : 'poor',
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'OVERALL POOL RATING',
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
            letterSpacing: 0.6,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            SizedBox(
              width: 84,
              height: 84,
              child: CustomPaint(
                painter: _ScoreRingPainter(
                  progress: (summary.score / 100).clamp(0, 1),
                  color: color,
                  track: Theme.of(context).colorScheme.surfaceContainerHighest,
                ),
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '${summary.score}',
                        key: const Key('peer-quality-score'),
                        style: Theme.of(context).textTheme.headlineSmall
                            ?.copyWith(
                              color: color,
                              fontWeight: FontWeight.w700,
                            ),
                      ),
                      Text(
                        '/ 100',
                        style: Theme.of(context).textTheme.labelSmall,
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    summary.rating.isEmpty ? 'Waiting' : summary.rating,
                    key: const Key('peer-quality-rating'),
                    style: Theme.of(context).textTheme.headlineSmall
                        ?.copyWith(color: color),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Most peers accept tunnel builds and stay reachable.',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            _MiniCount(
              label: 'Profiled peers',
              value: formatCount(summary.profiledPeers),
            ),
            _MiniCount(
              label: 'Active sessions',
              value: formatCount(summary.activeSessions),
            ),
          ],
        ),
      ],
    );
  }
}

class _QualityTiers extends StatelessWidget {
  const _QualityTiers({required this.summary});

  final PeerQualitySummary summary;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'QUALITY TIERS',
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
            letterSpacing: 0.6,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 10),
        ClipRRect(
          borderRadius: BorderRadius.circular(99),
          child: SizedBox(
            key: const Key('peer-quality-tier-bar'),
            height: 12,
            child: Row(
              children: [
                _TierFlex(tier: 'good', count: summary.goodCount),
                _TierFlex(tier: 'fair', count: summary.fairCount),
                _TierFlex(tier: 'poor', count: summary.poorCount),
                _TierFlex(tier: 'unreachable', count: summary.unreachableCount),
                if (summary.profiledPeers == 0)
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
        const SizedBox(height: 12),
        Wrap(
          spacing: 16,
          runSpacing: 8,
          children: [
            _TierLegend(
              tier: 'good',
              label: 'Good',
              percent: summary.goodPercent,
              count: summary.goodCount,
            ),
            _TierLegend(
              tier: 'fair',
              label: 'Fair',
              percent: summary.fairPercent,
              count: summary.fairCount,
            ),
            _TierLegend(
              tier: 'poor',
              label: 'Poor',
              percent: summary.poorPercent,
              count: summary.poorCount,
            ),
            _TierLegend(
              tier: 'unreachable',
              label: 'Unreachable',
              percent: summary.unreachablePercent,
              count: summary.unreachableCount,
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          'Tiers from tunnel acceptance, timeouts and reachability',
          style: Theme.of(context).textTheme.bodySmall
              ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
      ],
    );
  }
}

class _TunnelAcceptance extends StatelessWidget {
  const _TunnelAcceptance({required this.summary});

  final PeerQualitySummary summary;

  @override
  Widget build(BuildContext context) {
    final rate = (summary.tunnelAcceptanceRate * 100);
    final good = ContrastPalette.peerTier(context, 'good');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'TUNNEL ACCEPTANCE',
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  letterSpacing: 0.6,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            Text(
              '${rate.toStringAsFixed(1)}%',
              key: const Key('peer-quality-acceptance'),
              style: Theme.of(context).textTheme.titleMedium
                  ?.copyWith(color: good, fontWeight: FontWeight.w700),
            ),
          ],
        ),
        const SizedBox(height: 10),
        ClipRRect(
          borderRadius: BorderRadius.circular(99),
          child: LinearProgressIndicator(
            minHeight: 10,
            value: summary.tunnelAcceptanceRate.clamp(0, 1),
            color: good,
            backgroundColor: Theme.of(context)
                .colorScheme
                .surfaceContainerHighest,
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            _MiniCount(
              label: 'Agreed',
              value: formatCount(summary.tunnelAgreed),
              color: good,
            ),
            _MiniCount(
              label: 'Declined',
              value: formatCount(summary.tunnelDeclined),
              color: ContrastPalette.peerTier(context, 'fair'),
            ),
            _MiniCount(
              label: 'No reply',
              value:
                  summary.tunnelNonReplied ==
                      summary.tunnelNonReplied.roundToDouble()
                  ? formatCount(summary.tunnelNonReplied.round())
                  : summary.tunnelNonReplied.toStringAsFixed(1),
              color: ContrastPalette.peerTier(context, 'poor'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          'Across all profiled peers, last 30 days',
          style: Theme.of(context).textTheme.bodySmall
              ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
      ],
    );
  }
}

class _ProfiledPeersCard extends StatelessWidget {
  const _ProfiledPeersCard({
    required this.summary,
    required this.peers,
    required this.matchCount,
    required this.empty,
    required this.search,
    required this.tier,
    required this.transport,
    required this.sort,
    required this.sortAsc,
    required this.page,
    required this.pageSize,
    required this.pageCount,
    required this.rangeStart,
    required this.rangeEnd,
    required this.onSearch,
    required this.onTier,
    required this.onTransport,
    required this.onSort,
    required this.onPageSize,
    required this.onPrev,
    required this.onNext,
  });

  final PeerQualitySummary summary;
  final List<PeerQualityPeer> peers;
  final int matchCount;
  final bool empty;
  final TextEditingController search;
  final String tier;
  final String transport;
  final String sort;
  final bool sortAsc;
  final int page;
  final int pageSize;
  final int pageCount;
  final int rangeStart;
  final int rangeEnd;
  final ValueChanged<String> onSearch;
  final ValueChanged<String> onTier;
  final ValueChanged<String> onTransport;
  final ValueChanged<String> onSort;
  final ValueChanged<int> onPageSize;
  final VoidCallback? onPrev;
  final VoidCallback? onNext;

  @override
  Widget build(BuildContext context) {
    return Card(
      key: const Key('peer-quality-table-card'),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 10,
              runSpacing: 10,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  'Profiled Peers',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                Text(
                  formatCount(summary.profiledPeers),
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
                SizedBox(
                  width: 240,
                  child: TextField(
                    key: const Key('peer-quality-search'),
                    controller: search,
                    onChanged: onSearch,
                    decoration: const InputDecoration(
                      isDense: true,
                      prefixIcon: Icon(Icons.search, size: 18),
                      hintText: 'Search IdentHash or country',
                    ),
                  ),
                ),
                _FilterChip(
                  key: const Key('peer-quality-tier-all'),
                  label: 'All  ${formatCount(summary.profiledPeers)}',
                  selected: tier == 'all',
                  onTap: () => onTier('all'),
                ),
                _FilterChip(
                  key: const Key('peer-quality-tier-good'),
                  label: 'Good',
                  selected: tier == 'good',
                  color: ContrastPalette.peerTier(context, 'good'),
                  onTap: () => onTier('good'),
                ),
                _FilterChip(
                  key: const Key('peer-quality-tier-fair'),
                  label: 'Fair',
                  selected: tier == 'fair',
                  color: ContrastPalette.peerTier(context, 'fair'),
                  onTap: () => onTier('fair'),
                ),
                _FilterChip(
                  key: const Key('peer-quality-tier-poor'),
                  label: 'Poor',
                  selected: tier == 'poor',
                  color: ContrastPalette.peerTier(context, 'poor'),
                  onTap: () => onTier('poor'),
                ),
                _FilterChip(
                  key: const Key('peer-quality-tier-unreachable'),
                  label: 'Unreachable',
                  selected: tier == 'unreachable',
                  color: ContrastPalette.peerTier(context, 'unreachable'),
                  onTap: () => onTier('unreachable'),
                ),
                DropdownButton<String>(
                  key: const Key('peer-quality-transport'),
                  value: transport,
                  underline: const SizedBox.shrink(),
                  items: const [
                    DropdownMenuItem(
                      value: 'all',
                      child: Text('Transport: All'),
                    ),
                    DropdownMenuItem(value: 'ntcp2', child: Text('NTCP2')),
                    DropdownMenuItem(value: 'ssu2', child: Text('SSU2')),
                    DropdownMenuItem(value: 'active', child: Text('Active')),
                  ],
                  onChanged: (value) {
                    if (value != null) onTransport(value);
                  },
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (empty)
              Text(
                summary.reason.isEmpty
                    ? 'Peer profiles appear after i2pd builds tunnels and writes peerProfiles/.'
                    : summary.reason,
                key: const Key('peer-quality-table-empty'),
              )
            else if (peers.isEmpty)
              const Text(
                'No profiled peers match the current search or filters.',
                key: Key('peer-quality-filter-empty'),
              )
            else ...[
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: SizedBox(
                  width: 1280,
                  child: Column(
                    children: [
                      _PeerHeader(sort: sort, sortAsc: sortAsc, onSort: onSort),
                      for (final peer in peers) _PeerRow(peer: peer),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              _PeerPaginationBar(
                matchCount: matchCount,
                page: page,
                pageSize: pageSize,
                pageCount: pageCount,
                rangeStart: rangeStart,
                rangeEnd: rangeEnd,
                onPageSize: onPageSize,
                onPrev: onPrev,
                onNext: onNext,
              ),
            ],
            if (summary.truncated) ...[
              const SizedBox(height: 8),
              Text(
                'Showing the ${formatCount(summary.returnedPeers)} highest-scoring peers of ${formatCount(summary.profiledPeers)}.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _PeerPaginationBar extends StatelessWidget {
  const _PeerPaginationBar({
    required this.matchCount,
    required this.page,
    required this.pageSize,
    required this.pageCount,
    required this.rangeStart,
    required this.rangeEnd,
    required this.onPageSize,
    required this.onPrev,
    required this.onNext,
  });

  final int matchCount;
  final int page;
  final int pageSize;
  final int pageCount;
  final int rangeStart;
  final int rangeEnd;
  final ValueChanged<int> onPageSize;
  final VoidCallback? onPrev;
  final VoidCallback? onNext;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = ContrastPalette.isDark(context);
    final muted = scheme.onSurfaceVariant;
    final noun = matchCount == 1 ? 'peer' : 'peers';
    final summary = matchCount <= 0
        ? 'Showing 0 of 0 peers'
        : 'Showing $rangeStart–$rangeEnd of $matchCount $noun';
    return Container(
      key: const Key('peer-quality-pagination'),
      padding: const EdgeInsets.fromLTRB(4, 10, 4, 2),
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(
            color: scheme.outlineVariant.withValues(alpha: dark ? 0.55 : 0.7),
          ),
        ),
      ),
      child: Wrap(
        spacing: 12,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        alignment: WrapAlignment.spaceBetween,
        children: [
          Text(
            summary,
            key: const Key('peer-quality-page-summary'),
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(color: muted),
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                'Per page',
                style: Theme.of(context).textTheme.labelSmall
                    ?.copyWith(color: muted),
              ),
              for (final size in const [10, 25, 50])
                _PageSizeChip(
                  key: Key('peer-quality-page-size-$size'),
                  label: '$size',
                  selected: pageSize == size,
                  onTap: () => onPageSize(size),
                ),
              const SizedBox(width: 4),
              TextButton(
                key: const Key('peer-quality-page-prev'),
                onPressed: onPrev,
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  foregroundColor: dark
                      ? ContrastPalette.mintAccent
                      : scheme.primary,
                  disabledForegroundColor: muted.withValues(alpha: 0.45),
                ),
                child: const Text('Prev'),
              ),
              Text(
                'Page $page of $pageCount',
                key: const Key('peer-quality-page-label'),
                style: Theme.of(context).textTheme.labelMedium
                    ?.copyWith(color: scheme.onSurface),
              ),
              TextButton(
                key: const Key('peer-quality-page-next'),
                onPressed: onNext,
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  foregroundColor: dark
                      ? ContrastPalette.mintAccent
                      : scheme.primary,
                  disabledForegroundColor: muted.withValues(alpha: 0.45),
                ),
                child: const Text('Next'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _PageSizeChip extends StatelessWidget {
  const _PageSizeChip({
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
    final dark = ContrastPalette.isDark(context);
    final accent = dark ? ContrastPalette.mintAccent : scheme.primary;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(99),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: selected
              ? accent.withValues(alpha: dark ? 0.18 : 0.12)
              : (dark
                    ? ContrastPalette.darkCard
                    : scheme.surfaceContainerHighest),
          borderRadius: BorderRadius.circular(99),
          border: Border.all(
            color: selected
                ? accent.withValues(alpha: dark ? 0.55 : 0.35)
                : scheme.outlineVariant.withValues(alpha: dark ? 0.45 : 0.6),
          ),
        ),
        child: Text(
          label,
          style: Theme.of(context).textTheme.labelMedium?.copyWith(
            color: selected ? accent : scheme.onSurfaceVariant,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
          ),
        ),
      ),
    );
  }
}

class _PeerHeader extends StatelessWidget {
  const _PeerHeader({
    required this.sort,
    required this.sortAsc,
    required this.onSort,
  });

  final String sort;
  final bool sortAsc;
  final ValueChanged<String> onSort;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.labelSmall?.copyWith(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
      letterSpacing: 0.4,
    );
    Widget cell(String label, String column, {int flex = 2}) {
      final selected = sort == column;
      return Expanded(
        flex: flex,
        child: InkWell(
          key: Key('peer-quality-sort-$column'),
          onTap: () => onSort(column),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
            child: Text(
              selected ? '$label ${sortAsc ? '↑' : '↓'}' : label,
              style: style,
            ),
          ),
        ),
      );
    }

    return Row(
      children: [
        cell('ROUTER IDENT', 'ident', flex: 3),
        cell('COUNTRY', 'country'),
        cell('TRANSPORT', 'transport'),
        cell('QUALITY', 'score', flex: 3),
        cell('TUNNEL A/D/N', 'tunnel', flex: 3),
        cell('TAKEN / REJECTED', 'usage', flex: 3),
        cell('CONNECTED', 'connected'),
        cell('LAST UNREACHABLE', 'unreachable', flex: 3),
        cell('RX / TX', 'traffic', flex: 3),
      ],
    );
  }
}

class _PeerRow extends StatelessWidget {
  const _PeerRow({required this.peer});

  final PeerQualityPeer peer;

  @override
  Widget build(BuildContext context) {
    final color = ContrastPalette.peerTier(context, peer.tier);
    final short = peer.identShort.isEmpty
        ? _shortIdent(peer.identHash)
        : peer.identShort;
    return Container(
      key: Key('peer-quality-row-${peer.identHash}'),
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(
            color: Theme.of(context).colorScheme.outlineVariant
                .withValues(alpha: 0.5),
          ),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            flex: 3,
            child: Tooltip(
              message: peer.identHash,
              child: InkWell(
                onTap: () => copyWithFeedback(
                  context,
                  peer.identHash,
                  message: 'Copied IdentHash',
                ),
                child: Text(
                  short,
                  style: Theme.of(context).textTheme.bodyMedium
                      ?.copyWith(fontFamily: 'monospace'),
                ),
              ),
            ),
          ),
          Expanded(
            flex: 2,
            child: Row(
              children: [
                if (peer.country.isNotEmpty)
                  CountryFlag(code: peer.country, name: peer.countryName),
                if (peer.country.isNotEmpty) const SizedBox(width: 6),
                Text(peer.country.isEmpty ? '—' : peer.country),
              ],
            ),
          ),
          Expanded(
            flex: 2,
            child: Align(
              alignment: Alignment.centerLeft,
              child: peer.transport.isEmpty
                  ? const Text('—')
                  : _TransportPill(label: peer.transport),
            ),
          ),
          Expanded(
            flex: 3,
            child: Row(
              children: [
                Text(
                  '${peer.score}',
                  style: TextStyle(color: color, fontWeight: FontWeight.w700),
                ),
                const SizedBox(width: 6),
                Flexible(child: _TierPill(tier: peer.tier)),
              ],
            ),
          ),
          Expanded(flex: 3, child: Text(_tunnelLabel(peer))),
          Expanded(flex: 3, child: Text('${peer.taken} / ${peer.rejected}')),
          Expanded(
            flex: 2,
            child: Text(
              peer.connected ? 'Yes' : 'No',
              style: TextStyle(
                color: peer.connected
                    ? ContrastPalette.peerTier(context, 'good')
                    : Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          Expanded(
            flex: 3,
            child: Text(
              _relativeTime(peer.lastUnreachable),
              style: TextStyle(
                color: peer.tier == 'unreachable'
                    ? ContrastPalette.peerTier(context, 'unreachable')
                    : null,
              ),
            ),
          ),
          Expanded(
            flex: 3,
            child: Text(
              peer.active
                  ? '${formatBytes(peer.rxBytes)} / ${formatBytes(peer.txBytes)}'
                  : '— / —',
            ),
          ),
        ],
      ),
    );
  }
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.color,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final accent = color ?? scheme.primary;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(99),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: selected
              ? accent.withValues(
                  alpha: ContrastPalette.isDark(context) ? 0.18 : 0.12,
                )
              : scheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(99),
        ),
        child: Text(
          label,
          style: Theme.of(context).textTheme.labelMedium
              ?.copyWith(color: selected ? accent : scheme.onSurfaceVariant),
        ),
      ),
    );
  }
}

class _TierPill extends StatelessWidget {
  const _TierPill({required this.tier});

  final String tier;

  @override
  Widget build(BuildContext context) {
    final color = ContrastPalette.peerTier(context, tier);
    final label = switch (tier) {
      'good' => 'Good',
      'fair' => 'Fair',
      'poor' => 'Poor',
      'unreachable' => 'Unreachable',
      _ => tier,
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: ContrastPalette.peerTierFill(context, tier),
        borderRadius: BorderRadius.circular(99),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(color: color),
      ),
    );
  }
}

class _TransportPill extends StatelessWidget {
  const _TransportPill({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: scheme.primary.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(99),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall
            ?.copyWith(color: scheme.primary),
      ),
    );
  }
}

class _TierFlex extends StatelessWidget {
  const _TierFlex({required this.tier, required this.count});

  final String tier;
  final int count;

  @override
  Widget build(BuildContext context) {
    if (count <= 0) return const SizedBox.shrink();
    return Expanded(
      flex: count,
      child: ColoredBox(color: ContrastPalette.peerTier(context, tier)),
    );
  }
}

class _TierLegend extends StatelessWidget {
  const _TierLegend({
    required this.tier,
    required this.label,
    required this.percent,
    required this.count,
  });

  final String tier;
  final String label;
  final int percent;
  final int count;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(
            color: ContrastPalette.peerTier(context, tier),
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        const SizedBox(width: 6),
        Text('$label  $percent%  ${formatCount(count)}'),
      ],
    );
  }
}

class _MiniCount extends StatelessWidget {
  const _MiniCount({required this.label, required this.value, this.color});

  final String label;
  final String value;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            value,
            style: Theme.of(context).textTheme.titleMedium
                ?.copyWith(color: color),
          ),
          Text(
            label,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _ScoreRingPainter extends CustomPainter {
  _ScoreRingPainter({
    required this.progress,
    required this.color,
    required this.track,
  });

  final double progress;
  final Color color;
  final Color track;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = math.min(size.width, size.height) / 2 - 6;
    final trackPaint = Paint()
      ..color = track
      ..style = PaintingStyle.stroke
      ..strokeWidth = 8
      ..strokeCap = StrokeCap.round;
    final valuePaint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 8
      ..strokeCap = StrokeCap.round;
    canvas.drawCircle(center, radius, trackPaint);
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      -math.pi / 2,
      2 * math.pi * progress,
      false,
      valuePaint,
    );
  }

  @override
  bool shouldRepaint(covariant _ScoreRingPainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.color != color;
}

String _shortIdent(String hash) {
  if (hash.length <= 10) return hash;
  return '${hash.substring(0, 4)}…${hash.substring(hash.length - 4)}';
}

String _tunnelLabel(PeerQualityPeer peer) {
  final attempts = peer.agreed + peer.declined + peer.nonReplied;
  final pct = attempts <= 0 ? 0 : (peer.tunnelAcceptanceRate * 100).round();
  final non = peer.nonReplied == peer.nonReplied.roundToDouble()
      ? '${peer.nonReplied.round()}'
      : peer.nonReplied.toStringAsFixed(1);
  return '${peer.agreed} / ${peer.declined} / $non  $pct%';
}

String _relativeTime(int epochSeconds) {
  if (epochSeconds <= 0) return '—';
  final delta = DateTime.now().difference(
    DateTime.fromMillisecondsSinceEpoch(epochSeconds * 1000),
  );
  if (delta.inMinutes < 1) return 'just now';
  if (delta.inMinutes < 60) return '${delta.inMinutes} min ago';
  if (delta.inHours < 48) return '${delta.inHours} h ago';
  return '${delta.inDays} d ago';
}
