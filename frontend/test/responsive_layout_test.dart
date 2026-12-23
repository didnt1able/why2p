import 'package:flutter_test/flutter_test.dart';
import 'package:i2pd_desktop/app_controller.dart';
import 'package:i2pd_desktop/main.dart';
import 'package:i2pd_desktop/models.dart';
import 'package:material_ui/material_ui.dart';

const _pages = [
  'dashboard',
  'metrics',
  'logs',
  'network',
  'tunnels',
  'services',
  'router',
  'browser',
  'addressbook',
  'directory',
  'torrents',
  'eepsites',
  'settings',
];

const _sizes = [
  Size(1280, 800),
  Size(1000, 800),
  Size(820, 800),
  Size(680, 800),
];

Future<void> _openPage(WidgetTester tester, String page) async {
  final nav = find.byKey(Key('nav-$page'));
  if (nav.evaluate().isEmpty) {
    await tester.drag(find.byType(ListView).first, const Offset(0, -480));
    await tester.pump();
  }
  expect(find.byKey(Key('nav-$page')), findsOneWidget);
  await tester.ensureVisible(find.byKey(Key('nav-$page')));
  await tester.tap(find.byKey(Key('nav-$page')));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
}

void _expectNoOverflow(WidgetTester tester, String label) {
  final errors = <Object>[];
  dynamic ex;
  while ((ex = tester.takeException()) != null) {
    errors.add(ex);
  }
  expect(errors, isEmpty, reason: '$label overflowed: $errors');
}

void main() {
  testWidgets('key screens stay overflow-free across desktop window widths', (
    tester,
  ) async {
    for (final size in _sizes) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      final controller = AppController(demo: true);
      await controller.boot();
      controller.setTheme(ThemeMode.dark);
      controller.metrics = MetricsSnapshot(
        downloadedBytes: 18 * 1024 * 1024 * 1024 + 400 * 1024 * 1024,
        downloadedAvailable: true,
        uploadedBytes: 4 * 1024 * 1024 * 1024 + 200 * 1024 * 1024,
        uploadedAvailable: true,
        bandwidthBytes: 22 * 1024 * 1024 * 1024 + 600 * 1024 * 1024,
        bandwidthAvailable: true,
        lifetimePeers: 1284,
        lifetimePeersAvailable: true,
      );
      controller.peerQuality = PeerQualitySnapshot(
        summary: PeerQualitySummary(
          available: true,
          score: 82,
          rating: 'Good',
          profiledPeers: 4,
          activeSessions: 3,
          goodCount: 2,
          fairCount: 1,
          unreachableCount: 1,
          goodPercent: 50,
          fairPercent: 25,
          unreachablePercent: 25,
          tunnelAgreed: 184,
          tunnelDeclined: 16,
          tunnelNonReplied: 8,
          tunnelAcceptanceRate: 0.885,
        ),
      );
      await tester.pumpWidget(I2pdDesktopApp(controller: controller));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      _expectNoOverflow(tester, 'dashboard ${size.width.toInt()}');

      for (final page in _pages) {
        await _openPage(tester, page);
        _expectNoOverflow(tester, '$page ${size.width.toInt()}');
      }

      await tester.tap(find.byKey(const Key('nav-metrics')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Peer pool quality'), findsNothing);
      expect(find.text('Peer Quality'), findsOneWidget);
      final downloaded = tester.getRect(
        find.byKey(const Key('metric-downloaded')),
      );
      final uploaded = tester.getRect(find.byKey(const Key('metric-uploaded')));
      final bandwidth = tester.getRect(
        find.byKey(const Key('metric-bandwidth')),
      );
      final peers = tester.getRect(find.byKey(const Key('metric-peers')));
      for (final rect in [uploaded, bandwidth, peers]) {
        expect(rect.width, closeTo(downloaded.width, 0.5));
        expect(rect.height, closeTo(downloaded.height, 0.5));
      }
      if (size.width >= 1000) {
        expect(uploaded.top, closeTo(downloaded.top, 0.5));
        expect(bandwidth.top, closeTo(downloaded.top, 0.5));
        expect(peers.top, closeTo(downloaded.top, 0.5));
      } else if (size.width >= 820) {
        expect(uploaded.top, closeTo(downloaded.top, 0.5));
      }
      _expectNoOverflow(tester, 'metrics layout ${size.width.toInt()}');

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 50));
    }
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  });
}
