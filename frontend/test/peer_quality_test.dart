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

Future<AppController> pumpMetrics(
  WidgetTester tester, {
  PeerQualitySnapshot? quality,
}) async {
  tester.view.physicalSize = const Size(1500, 1200);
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
    expect(find.text('Germany').evaluate().isNotEmpty || find.text('DE').evaluate().isNotEmpty, isTrue);
  });

  testWidgets('peer quality empty state explains missing profiles', (
    tester,
  ) async {
    await pumpMetrics(tester);
    expect(find.byKey(const Key('peer-quality-empty')), findsOneWidget);
    expect(
      find.textContaining('peerProfiles/'),
      findsWidgets,
    );
    expect(find.byKey(const Key('peer-quality-table-empty')), findsOneWidget);
  });

  testWidgets('peer quality filters by tier and transport', (tester) async {
    await pumpMetrics(tester, quality: samplePeerQuality());
    expect(find.byKey(const Key('peer-quality-row-a9f3c1d8deadbeef')), findsOneWidget);
    expect(find.byKey(const Key('peer-quality-row-e4c177b3ffffaaaa')), findsOneWidget);

    await tester.tap(find.byKey(const Key('peer-quality-tier-fair')));
    await tester.pump();
    expect(find.byKey(const Key('peer-quality-row-e4c177b3ffffaaaa')), findsOneWidget);
    expect(find.byKey(const Key('peer-quality-row-a9f3c1d8deadbeef')), findsNothing);

    await tester.tap(find.byKey(const Key('peer-quality-tier-all')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('peer-quality-transport')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('SSU2').last);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('peer-quality-row-c27b41e0cafebabe')), findsOneWidget);
    expect(find.byKey(const Key('peer-quality-row-a9f3c1d8deadbeef')), findsNothing);
  });

  testWidgets('peer quality search and sorting change the table', (tester) async {
    await pumpMetrics(tester, quality: samplePeerQuality());
    await tester.enterText(find.byKey(const Key('peer-quality-search')), 'France');
    await tester.pump();
    expect(find.byKey(const Key('peer-quality-row-bc6fe183ffffbbbb')), findsOneWidget);
    expect(find.byKey(const Key('peer-quality-row-a9f3c1d8deadbeef')), findsNothing);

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

  testWidgets('clear stale profiles asks for confirmation and reports removal', (
    tester,
  ) async {
    final controller = await pumpMetrics(tester, quality: samplePeerQuality());
    await tester.tap(find.byKey(const Key('peer-quality-clear-stale')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('peer-quality-clear-dialog')), findsOneWidget);
    await tester.tap(find.byKey(const Key('peer-quality-clear-confirm')));
    await tester.pumpAndSettle();
    expect(find.text('Removed 1 stale profile.'), findsOneWidget);
    expect(controller.peerQuality.peers, hasLength(3));
    expect(
      find.byKey(const Key('peer-quality-row-bc6fe183ffffbbbb')),
      findsNothing,
    );
  });
}
