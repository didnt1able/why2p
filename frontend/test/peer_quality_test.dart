import 'package:flutter_test/flutter_test.dart';
import 'package:i2pd_desktop/app_controller.dart';
import 'package:i2pd_desktop/main.dart';
import 'package:i2pd_desktop/models.dart';
import 'package:material_ui/material_ui.dart';

PeerQualitySnapshot samplePeerQuality() {
  final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
  return PeerQualitySnapshot(
    summary: PeerQualitySummary(
      available: true,
      score: 82,
      rating: 'Good',
      profiledPeers: 4,
      activeSessions: 3,
      goodCount: 2,
      fairCount: 1,
      poorCount: 0,
      unreachableCount: 1,
      goodPercent: 50,
      fairPercent: 25,
      poorPercent: 0,
      unreachablePercent: 25,
      tunnelAgreed: 184,
      tunnelDeclined: 16,
      tunnelNonReplied: 8,
      tunnelAcceptanceRate: 0.885,
      staleProfiles: 1,
      returnedPeers: 4,
    ),
    peers: [
      PeerQualityPeer(
        identHash: 'a9f3c1d8deadbeef',
        identShort: 'a9f3…beef',
        country: 'DE',
        countryName: 'Germany',
        transport: 'NTCP2',
        score: 94,
        tier: 'good',
        agreed: 142,
        declined: 3,
        nonReplied: 1,
        tunnelAcceptanceRate: 0.97,
        taken: 38,
        rejected: 1,
        connected: true,
        active: true,
        rxBytes: 4800,
        txBytes: 3100,
      ),
      PeerQualityPeer(
        identHash: 'c27b41e0cafebabe',
        identShort: 'c27b…babe',
        country: 'NL',
        countryName: 'Netherlands',
        transport: 'SSU2',
        score: 91,
        tier: 'good',
        agreed: 118,
        declined: 4,
        nonReplied: 2,
        tunnelAcceptanceRate: 0.95,
        taken: 29,
        connected: true,
        active: true,
        rxBytes: 2600,
        txBytes: 3400,
      ),
      PeerQualityPeer(
        identHash: 'e4c177b3ffffaaaa',
        identShort: 'e4c1…aaaa',
        country: 'US',
        countryName: 'United States',
        transport: 'NTCP2',
        score: 79,
        tier: 'fair',
        agreed: 64,
        declined: 9,
        nonReplied: 6,
        tunnelAcceptanceRate: 0.81,
        taken: 15,
        rejected: 3,
        connected: true,
        active: true,
        rxBytes: 860,
        txBytes: 1400,
        lastUnreachable: now - 5 * 3600,
      ),
      PeerQualityPeer(
        identHash: 'bc6fe183ffffbbbb',
        identShort: 'bc6f…bbbb',
        country: 'FR',
        countryName: 'France',
        transport: 'NTCP2',
        score: 12,
        tier: 'unreachable',
        agreed: 3,
        declined: 6,
        nonReplied: 28,
        tunnelAcceptanceRate: 0.08,
        rejected: 4,
        connected: false,
        lastUnreachable: now - 240,
        stale: true,
      ),
    ],
  );
}

PeerQualitySnapshot manyPeerQuality(int count, {int staleTail = 0}) {
  final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
  const countries = [
    ('DE', 'Germany'),
    ('NL', 'Netherlands'),
    ('US', 'United States'),
    ('FR', 'France'),
    ('SE', 'Sweden'),
  ];
  final peers = <PeerQualityPeer>[
    for (var i = 0; i < count; i++)
      PeerQualityPeer(
        identHash: 'peer${i.toString().padLeft(4, '0')}identhash',
        identShort: 'p${i.toString().padLeft(2, '0')}…hash',
        country: countries[i % countries.length].$1,
        countryName: countries[i % countries.length].$2,
        transport: i.isEven ? 'NTCP2' : 'SSU2',
        score: 100 - (i % 90),
        tier: i % 11 == 10
            ? 'unreachable'
            : i % 3 == 0
            ? 'good'
            : i % 3 == 1
            ? 'fair'
            : 'poor',
        agreed: 40 + i,
        declined: i % 5,
        nonReplied: (i % 4).toDouble(),
        tunnelAcceptanceRate: 0.9,
        taken: 10 + i,
        rejected: i % 3,
        connected: i.isEven,
        active: i.isEven,
        rxBytes: 1000 + i * 10,
        txBytes: 800 + i * 8,
        lastUnreachable: i % 11 == 10 ? now - 600 : 0,
        stale: staleTail > 0 && i >= count - staleTail,
      ),
  ];
  int countTier(String tier) => peers.where((peer) => peer.tier == tier).length;
  final good = countTier('good');
  final fair = countTier('fair');
  final poor = countTier('poor');
  final unreachable = countTier('unreachable');
  int percent(int value) => count == 0 ? 0 : ((value * 100) / count).round();
  return PeerQualitySnapshot(
    summary: PeerQualitySummary(
      available: true,
      score: 80,
      rating: 'Good',
      profiledPeers: count,
      activeSessions: peers.where((peer) => peer.active).length,
      goodCount: good,
      fairCount: fair,
      poorCount: poor,
      unreachableCount: unreachable,
      goodPercent: percent(good),
      fairPercent: percent(fair),
      poorPercent: percent(poor),
      unreachablePercent: percent(unreachable),
      tunnelAgreed: 184,
      tunnelDeclined: 16,
      tunnelNonReplied: 8,
      tunnelAcceptanceRate: 0.885,
      staleProfiles: staleTail,
      returnedPeers: count,
    ),
    peers: peers,
  );
}

Finder peerRows() {
  return find.byWidgetPredicate((widget) {
    final key = widget.key;
    return key is ValueKey<String> && key.value.startsWith('peer-quality-row-');
  });
}

int visiblePeerRows() => peerRows().evaluate().length;

Future<void> revealTable(WidgetTester tester) async {
  await tester.ensureVisible(find.byKey(const Key('peer-quality-table-card')));
  await tester.pump();
}

Future<void> revealPagination(WidgetTester tester) async {
  final footer = find.byKey(const Key('peer-quality-pagination'));
  if (footer.evaluate().isEmpty) {
    await revealTable(tester);
  }
  final visibleFooter = find.byKey(const Key('peer-quality-pagination'));
  if (visibleFooter.evaluate().isEmpty) return;
  await tester.ensureVisible(visibleFooter);
  await tester.pump();
}

Future<void> revealControl(WidgetTester tester, Key key) async {
  final finder = find.byKey(key);
  if (finder.evaluate().isEmpty) {
    await revealTable(tester);
  }
  await tester.ensureVisible(find.byKey(key));
  await tester.pump();
}

Future<AppController> pumpMetrics(
  WidgetTester tester, {
  PeerQualitySnapshot? quality,
}) async {
  tester.view.physicalSize = const Size(1600, 2400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  final controller = AppController(demo: true);
  await controller.boot();
  if (quality != null) {
    controller.peerQuality = quality;
    controller.metrics = MetricsSnapshot(peerQuality: quality.summary);
  }
  await tester.pumpWidget(I2pdDesktopApp(controller: controller));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
  await tester.tap(find.byIcon(Icons.bar_chart_outlined));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
  return controller;
}

void main() {
  test('parses peer quality snapshot without inventing values', () {
    final snap = PeerQualitySnapshot.fromJson({
      'available': true,
      'score': 82,
      'rating': 'Good',
      'profiledPeers': 2,
      'peers': [
        {'identHash': 'abc', 'score': 90, 'tier': 'good'},
      ],
    });
    expect(snap.summary.score, 82);
    expect(snap.peers, hasLength(1));
    expect(snap.peers.first.tier, 'good');
  });

  testWidgets('peer quality summary card shows pool rating and tiers', (
    tester,
  ) async {
    await pumpMetrics(tester, quality: samplePeerQuality());
    expect(find.byKey(const Key('peer-quality-card')), findsOneWidget);
    expect(find.byKey(const Key('peer-quality-score')), findsOneWidget);
    expect(find.text('82'), findsWidgets);
    expect(find.byKey(const Key('peer-quality-rating')), findsOneWidget);
    expect(find.text('Good'), findsWidgets);
    expect(find.byKey(const Key('peer-quality-tier-bar')), findsOneWidget);
    expect(find.byKey(const Key('peer-quality-acceptance')), findsOneWidget);
    expect(find.text('a9f3…beef'), findsOneWidget);
    expect(
      find.text('Germany').evaluate().isNotEmpty ||
          find.text('DE').evaluate().isNotEmpty,
      isTrue,
    );
  });

  testWidgets('peer quality empty state explains missing profiles', (
    tester,
  ) async {
    await pumpMetrics(tester);
    expect(find.byKey(const Key('peer-quality-empty')), findsOneWidget);
    expect(find.textContaining('peerProfiles/'), findsWidgets);
    expect(find.byKey(const Key('peer-quality-table-empty')), findsOneWidget);
    expect(find.byKey(const Key('peer-quality-pagination')), findsNothing);
    expect(find.textContaining('Showing 1–0'), findsNothing);
  });

  testWidgets('peer quality filters by tier and transport', (tester) async {
    await pumpMetrics(tester, quality: samplePeerQuality());
    expect(
      find.byKey(const Key('peer-quality-row-a9f3c1d8deadbeef')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('peer-quality-row-e4c177b3ffffaaaa')),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const Key('peer-quality-tier-fair')));
    await tester.pump();
    expect(
      find.byKey(const Key('peer-quality-row-e4c177b3ffffaaaa')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('peer-quality-row-a9f3c1d8deadbeef')),
      findsNothing,
    );

    await tester.tap(find.byKey(const Key('peer-quality-tier-all')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('peer-quality-transport')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('SSU2').last);
    await tester.pumpAndSettle();
    expect(
      find.byKey(const Key('peer-quality-row-c27b41e0cafebabe')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('peer-quality-row-a9f3c1d8deadbeef')),
      findsNothing,
    );
  });

  testWidgets('peer quality search and sorting change the table', (
    tester,
  ) async {
    await pumpMetrics(tester, quality: samplePeerQuality());
    await tester.enterText(
      find.byKey(const Key('peer-quality-search')),
      'France',
    );
    await tester.pump();
    expect(
      find.byKey(const Key('peer-quality-row-bc6fe183ffffbbbb')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('peer-quality-row-a9f3c1d8deadbeef')),
      findsNothing,
    );

    await tester.enterText(find.byKey(const Key('peer-quality-search')), '');
    await tester.pump();
    await tester.tap(find.byKey(const Key('peer-quality-sort-ident')));
    await tester.pump();
    final first = tester.getTopLeft(
      find.byKey(const Key('peer-quality-row-a9f3c1d8deadbeef')),
    );
    final second = tester.getTopLeft(
      find.byKey(const Key('peer-quality-row-bc6fe183ffffbbbb')),
    );
    expect(first.dy, lessThan(second.dy));
  });

  testWidgets(
    'clear stale profiles asks for confirmation and reports removal',
    (tester) async {
      final controller = await pumpMetrics(
        tester,
        quality: samplePeerQuality(),
      );
      await tester.tap(find.byKey(const Key('peer-quality-clear-stale')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('peer-quality-clear-dialog')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('peer-quality-clear-confirm')));
      await tester.pumpAndSettle();
      expect(find.text('Removed 1 stale profile.'), findsOneWidget);
      expect(controller.peerQuality.peers, hasLength(3));
      expect(
        find.byKey(const Key('peer-quality-row-bc6fe183ffffbbbb')),
        findsNothing,
      );
    },
  );

  testWidgets('profiled peers default to 10 rows and paginate with next/prev', (
    tester,
  ) async {
    await pumpMetrics(tester, quality: manyPeerQuality(18));
    await revealTable(tester);
    expect(visiblePeerRows(), 10);
    expect(
      find.byKey(const Key('peer-quality-row-peer0000identhash')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('peer-quality-row-peer0010identhash')),
      findsNothing,
    );
    await revealPagination(tester);
    expect(find.text('Showing 1–10 of 18 peers'), findsOneWidget);
    expect(find.byKey(const Key('peer-quality-page-size-10')), findsOneWidget);
    expect(find.byKey(const Key('peer-quality-page-size-25')), findsOneWidget);
    expect(find.byKey(const Key('peer-quality-page-size-50')), findsOneWidget);
    expect(find.text('Page 1 of 2'), findsOneWidget);
    expect(
      tester
          .widget<TextButton>(find.byKey(const Key('peer-quality-page-prev')))
          .onPressed,
      isNull,
    );

    await tester.tap(find.byKey(const Key('peer-quality-page-next')));
    await tester.pump();
    await revealPagination(tester);
    expect(find.text('Showing 11–18 of 18 peers'), findsOneWidget);
    expect(find.text('Page 2 of 2'), findsOneWidget);
    expect(
      tester
          .widget<TextButton>(find.byKey(const Key('peer-quality-page-next')))
          .onPressed,
      isNull,
    );
    await revealTable(tester);
    expect(visiblePeerRows(), 8);
    expect(
      find.byKey(const Key('peer-quality-row-peer0000identhash')),
      findsNothing,
    );
    expect(
      find.byKey(const Key('peer-quality-row-peer0010identhash')),
      findsOneWidget,
    );

    await revealPagination(tester);
    await tester.tap(find.byKey(const Key('peer-quality-page-prev')));
    await tester.pump();
    await revealPagination(tester);
    expect(find.text('Showing 1–10 of 18 peers'), findsOneWidget);
    expect(find.text('Page 1 of 2'), findsOneWidget);
    await revealTable(tester);
    expect(visiblePeerRows(), 10);
  });

  testWidgets('profiled peers page size switches between 10, 25, and 50', (
    tester,
  ) async {
    await pumpMetrics(tester, quality: manyPeerQuality(48));
    await revealTable(tester);
    expect(visiblePeerRows(), 10);
    await revealPagination(tester);
    expect(find.text('Showing 1–10 of 48 peers'), findsOneWidget);
    expect(find.text('Page 1 of 5'), findsOneWidget);

    await tester.tap(find.byKey(const Key('peer-quality-page-size-25')));
    await tester.pump();
    await revealPagination(tester);
    expect(find.text('Showing 1–25 of 48 peers'), findsOneWidget);
    expect(find.text('Page 1 of 2'), findsOneWidget);
    await tester.ensureVisible(
      find.byKey(const Key('peer-quality-row-peer0024identhash')),
    );
    await tester.pump();
    expect(
      find.byKey(const Key('peer-quality-row-peer0024identhash')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('peer-quality-row-peer0025identhash')),
      findsNothing,
    );

    await revealPagination(tester);
    await tester.tap(find.byKey(const Key('peer-quality-page-size-50')));
    await tester.pump();
    await revealPagination(tester);
    expect(find.text('Showing 1–48 of 48 peers'), findsOneWidget);
    expect(find.text('Page 1 of 1'), findsOneWidget);
    await tester.ensureVisible(
      find.byKey(const Key('peer-quality-row-peer0047identhash')),
    );
    await tester.pump();
    expect(
      find.byKey(const Key('peer-quality-row-peer0047identhash')),
      findsOneWidget,
    );

    await revealPagination(tester);
    await tester.tap(find.byKey(const Key('peer-quality-page-size-10')));
    await tester.pump();
    await revealTable(tester);
    expect(visiblePeerRows(), 10);
    await revealPagination(tester);
    expect(find.text('Showing 1–10 of 48 peers'), findsOneWidget);
  });

  testWidgets(
    'profiled peers reset to page 1 when search, filters, or sort change',
    (tester) async {
      await pumpMetrics(tester, quality: manyPeerQuality(48));
      await revealPagination(tester);
      await tester.tap(find.byKey(const Key('peer-quality-page-next')));
      await tester.pump();
      expect(find.text('Page 2 of 5'), findsOneWidget);

      await revealControl(tester, const Key('peer-quality-search'));
      await tester.enterText(
        find.byKey(const Key('peer-quality-search')),
        'France',
      );
      await tester.pump();
      await revealPagination(tester);
      expect(find.text('Page 1 of 1'), findsOneWidget);
      expect(find.text('Showing 1–9 of 9 peers'), findsOneWidget);
      await revealTable(tester);
      expect(visiblePeerRows(), 9);

      await revealControl(tester, const Key('peer-quality-search'));
      await tester.enterText(find.byKey(const Key('peer-quality-search')), '');
      await tester.pump();
      await revealPagination(tester);
      await tester.tap(find.byKey(const Key('peer-quality-page-next')));
      await tester.pump();
      expect(find.text('Page 2 of 5'), findsOneWidget);

      await revealControl(tester, const Key('peer-quality-tier-good'));
      await tester.tap(find.byKey(const Key('peer-quality-tier-good')));
      await tester.pump();
      await revealPagination(tester);
      expect(find.text('Page 1 of 2'), findsOneWidget);
      expect(find.textContaining('Showing 1–10 of'), findsOneWidget);

      await revealControl(tester, const Key('peer-quality-tier-all'));
      await tester.tap(find.byKey(const Key('peer-quality-tier-all')));
      await tester.pump();
      await revealPagination(tester);
      await tester.tap(find.byKey(const Key('peer-quality-page-next')));
      await tester.pump();
      expect(find.text('Page 2 of 5'), findsOneWidget);

      await revealControl(tester, const Key('peer-quality-transport'));
      await tester.tap(find.byKey(const Key('peer-quality-transport')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('SSU2').last);
      await tester.pumpAndSettle();
      await revealPagination(tester);
      expect(find.text('Page 1 of 3'), findsOneWidget);
      expect(find.text('Showing 1–10 of 24 peers'), findsOneWidget);

      await revealControl(tester, const Key('peer-quality-transport'));
      await tester.tap(find.byKey(const Key('peer-quality-transport')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Transport: All').last);
      await tester.pumpAndSettle();
      await revealPagination(tester);
      await tester.tap(find.byKey(const Key('peer-quality-page-next')));
      await tester.pump();
      expect(find.text('Page 2 of 5'), findsOneWidget);

      await revealControl(tester, const Key('peer-quality-sort-ident'));
      await tester.tap(find.byKey(const Key('peer-quality-sort-ident')));
      await tester.pump();
      await revealPagination(tester);
      expect(find.text('Page 1 of 5'), findsOneWidget);
      expect(find.text('Showing 1–10 of 48 peers'), findsOneWidget);
    },
  );

  testWidgets('profiled peers clamp the current page when the list shrinks', (
    tester,
  ) async {
    final controller = await pumpMetrics(tester, quality: manyPeerQuality(25));
    await revealPagination(tester);
    await tester.tap(find.byKey(const Key('peer-quality-page-next')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('peer-quality-page-next')));
    await tester.pump();
    await revealPagination(tester);
    expect(find.text('Page 3 of 3'), findsOneWidget);
    expect(find.text('Showing 21–25 of 25 peers'), findsOneWidget);

    final shrunk = manyPeerQuality(12);
    controller.peerQuality = shrunk;
    controller.metrics = MetricsSnapshot(peerQuality: shrunk.summary);
    controller.markChanged();
    await tester.pump();
    await tester.pump();
    await revealPagination(tester);
    expect(find.text('Page 2 of 2'), findsOneWidget);
    expect(find.text('Showing 11–12 of 12 peers'), findsOneWidget);
    await revealTable(tester);
    expect(visiblePeerRows(), 2);
    expect(find.textContaining('Showing 1–0'), findsNothing);
  });

  testWidgets('profiled peers hide pagination when search matches nothing', (
    tester,
  ) async {
    await pumpMetrics(tester, quality: manyPeerQuality(18));
    await revealControl(tester, const Key('peer-quality-search'));
    await tester.enterText(
      find.byKey(const Key('peer-quality-search')),
      'no-such-peer',
    );
    await tester.pump();
    expect(find.byKey(const Key('peer-quality-filter-empty')), findsOneWidget);
    expect(find.byKey(const Key('peer-quality-pagination')), findsNothing);
    expect(find.textContaining('Showing 1–0'), findsNothing);
    expect(visiblePeerRows(), 0);
  });

  testWidgets(
    'clearing stale profiles clamps pagination after the list shrinks',
    (tester) async {
      final controller = await pumpMetrics(
        tester,
        quality: manyPeerQuality(16, staleTail: 8),
      );
      await revealPagination(tester);
      await tester.tap(find.byKey(const Key('peer-quality-page-next')));
      await tester.pump();
      expect(find.text('Page 2 of 2'), findsOneWidget);

      await revealControl(tester, const Key('peer-quality-clear-stale'));
      await tester.tap(find.byKey(const Key('peer-quality-clear-stale')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('peer-quality-clear-confirm')));
      await tester.pumpAndSettle();
      await revealPagination(tester);
      expect(controller.peerQuality.peers, hasLength(8));
      expect(find.text('Showing 1–8 of 8 peers'), findsOneWidget);
      expect(find.text('Page 1 of 1'), findsOneWidget);
      await revealTable(tester);
      expect(visiblePeerRows(), 8);
    },
  );
}
