import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:i2pd_desktop/app_controller.dart';
import 'package:i2pd_desktop/country_flag.dart';
import 'package:i2pd_desktop/main.dart';
import 'package:i2pd_desktop/hop_radar.dart';
import 'package:i2pd_desktop/log_parse.dart';
import 'package:i2pd_desktop/models.dart';
import 'package:i2pd_desktop/theme.dart';
import 'package:i2pd_desktop/torrent_drop.dart';
import 'package:i2pd_desktop/torrent_drop_card.dart';

Finder networkScroller(WidgetTester tester) {
  final nodes = find
      .descendant(
        of: find.byKey(const Key('network-list')),
        matching: find.byType(Scrollable),
      )
      .evaluate();
  Element? tallest;
  var height = 0.0;
  for (final element in nodes) {
    final box = element.renderObject;
    if (box is RenderBox && box.hasSize && box.size.height > height) {
      height = box.size.height;
      tallest = element;
    }
  }
  expect(tallest, isNotNull);
  return find.byElementPredicate((element) => identical(element, tallest));
}

Future<void> reveal(WidgetTester tester, Key key) async {
  final target = find.byKey(key);
  for (var step = 0; step < 20; step++) {
    if (target.hitTestable().evaluate().isNotEmpty) return;
    await tester.drag(networkScroller(tester), const Offset(0, -420));
    await tester.pump(const Duration(milliseconds: 40));
  }
  expect(target.hitTestable(), findsOneWidget);
}

List<String> _torrentCardOrder(WidgetTester tester) {
  const ids = ['demo', 'demo-update', 'demo-seed', 'demo-paused'];
  final visible = <(double, String)>[];
  for (final id in ids) {
    final finder = find.byKey(Key('torrent-card-$id'));
    if (finder.evaluate().isEmpty) continue;
    visible.add((tester.getTopLeft(finder).dy, id));
  }
  visible.sort((a, b) => a.$1.compareTo(b.$1));
  return [for (final entry in visible) entry.$2];
}

Future<void> _chooseTorrentSort(WidgetTester tester, String label) async {
  await tester.tap(find.byKey(const Key('torrent-sort')));
  await tester.pumpAndSettle();
  await tester.tap(find.text(label).last);
  await tester.pumpAndSettle();
}

void main() {
  test('formats rates and uptime', () {
    expect(formatRate(2048), '2.0 KB/s');
    expect(formatUptime(65000), '1m 5s');
    expect(formatBytes(29182861), '27.8 MB');
    expect(formatCount(1284), '1,284');
  });

  test('maps country codes to bundled flag assets', () {
    expect(CountryFlag.assetFor('DE'), 'assets/flags/de.png');
    expect(CountryFlag.assetFor('us'), 'assets/flags/us.png');
    expect(CountryFlag.assetFor('ZZ'), isNull);
    expect(CountryFlag.assetFor(''), isNull);
    expect(CountryFlag.assetFor('USA'), isNull);
  });

  test('parses metrics snapshot without inventing values', () {
    final snap = MetricsSnapshot.fromJson({
      'downloadedAvailable': false,
      'countriesAvailable': false,
      'countriesReason': 'Country lookup is unavailable because the local country database is missing.',
      'countries': [],
    });
    expect(snap.downloadedAvailable, isFalse);
    expect(snap.countries, isEmpty);
    expect(snap.countriesReason, contains('unavailable'));
    expect(snap.bandwidthHistory1h, isEmpty);
    expect(snap.trafficSplitAvailable, isFalse);
    expect(snap.tunnelHealthAvailable, isFalse);
  });

  test('parses expanded metrics history without inventing values', () {
    final snap = MetricsSnapshot.fromJson({
      'downloadBps': 2048,
      'uploadBps': 1024,
      'bandwidthHistoryAvailable': true,
      'bandwidthHistory1h': [
        {'t': 10, 'inboundBps': 1000, 'outboundBps': 500},
        {'t': 25, 'inboundBps': 1200, 'outboundBps': 600},
      ],
      'trafficSplitAvailable': true,
      'ownBytes': 900,
      'transitBytes': 80,
      'ownPercent': 92,
      'transitPercent': 8,
      'tunnelHealthAvailable': true,
      'tunnelSuccessRate': 81,
      'inboundTunnels': 3,
      'outboundTunnels': 4,
      'transitTunnels': 7,
      'transportMixAvailable': true,
      'connectedPeers': 5,
      'ntcp2Peers': 3,
      'ssu2Peers': 2,
      'ipv4Peers': 4,
      'ipv6Peers': 1,
      'uptimeAvailable': true,
      'uptimeMs': 125000,
      'longestUptimeAvailable': true,
      'longestUptimeMs': 200000,
    });
    expect(snap.bandwidthHistory1h, hasLength(2));
    expect(snap.ownBytes, 900);
    expect(snap.transitBytes, 80);
    expect(snap.tunnelSuccessRate, 81);
    expect(snap.ssu2Peers, 2);
    expect(formatUptimeLong(200000000), '2d 7h');
  });

  test('parses status snapshot', () {
    final snap = StatusSnapshot.fromJson({
      'process': {'state': 'running', 'pid': 9},
      'router': {'ready': true, 'knownPeers': 12, 'inboundBps': 1000},
      'config': {
        'ifname': 'wg0',
        'httpproxy': {'enabled': true, 'port': 4444},
      },
      'proxies': {'http': '127.0.0.1:4444'},
    });
    expect(snap.process.state, 'running');
    expect(snap.router.knownPeers, 12);
    expect(snap.config.ifname, 'wg0');
  });

  testWidgets('dashboard shows router controls', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final controller = AppController(demo: true);
    await controller.boot();
    await tester.pumpWidget(I2pdDesktopApp(controller: controller));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Dashboard'), findsWidgets);
    expect(find.text('Launch I2P Browser'), findsOneWidget);
    expect(find.text('Start'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Tunnel activity'),
      300,
      scrollable: find.descendant(
        of: find.byKey(const Key('dashboard-list')),
        matching: find.byType(Scrollable),
      ),
    );
    expect(find.text('Tunnel activity'), findsOneWidget);
    expect(find.byKey(const Key('tf-5m')), findsOneWidget);
    await tester.tap(find.byIcon(Icons.lan_outlined));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Network'), findsWidgets);
    expect(find.byKey(const Key('perf-stealth')), findsOneWidget);
    expect(find.byKey(const Key('nat-card')), findsOneWidget);
    expect(find.byKey(const Key('route-warning')), findsOneWidget);
    expect(find.byKey(const Key('recheck-route')), findsOneWidget);
    expect(find.byKey(const Key('perf-active-balanced')), findsOneWidget);
    await tester.tap(find.byKey(const Key('recheck-route')));
    await tester.pump();
    expect(find.text('Checking route'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byKey(const Key('route-warning')), findsOneWidget);
    await reveal(tester, const Key('route-summary'));
    expect(find.byKey(const Key('route-summary')), findsOneWidget);
    expect(find.textContaining('Checked'), findsWidgets);
    expect(find.textContaining('dev '), findsWidgets);
    expect(find.textContaining('10.8.0.2'), findsWidgets);
  });

  testWidgets('addressbook search filters hosts while typing', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final controller = AppController(demo: true);
    await controller.boot();
    await tester.pumpWidget(I2pdDesktopApp(controller: controller));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byIcon(Icons.menu_book_outlined));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('forum.i2p'), findsOneWidget);
    expect(find.text('reg.i2p'), findsOneWidget);
    expect(find.text('stats.i2p'), findsOneWidget);

    await tester.enterText(
      find.byKey(const Key('addressbook-search')),
      'forum',
    );
    await tester.pump();
    expect(find.text('forum.i2p'), findsOneWidget);
    expect(find.text('reg.i2p'), findsNothing);
    expect(find.text('stats.i2p'), findsNothing);

    await tester.enterText(find.byKey(const Key('addressbook-search')), 'REG');
    await tester.pump();
    await tester.tap(find.byKey(const Key('addressbook-search-button')));
    await tester.pump();
    expect(find.text('reg.i2p'), findsOneWidget);
    expect(find.text('forum.i2p'), findsNothing);

    await tester.enterText(find.byKey(const Key('addressbook-search')), '');
    await tester.pump();
    expect(find.text('forum.i2p'), findsOneWidget);
    expect(find.text('reg.i2p'), findsOneWidget);
    expect(find.text('stats.i2p'), findsOneWidget);
    expect(
      controller.hosts.map((e) => e.host),
      containsAll(['reg.i2p', 'forum.i2p', 'stats.i2p']),
    );

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('addressbook delete confirms and removes the entry', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final controller = AppController(demo: true);
    await controller.boot();
    await tester.pumpWidget(I2pdDesktopApp(controller: controller));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    await tester.tap(find.byIcon(Icons.menu_book_outlined));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Addressbook'), findsWidgets);
    expect(find.text('forum.i2p'), findsOneWidget);
    expect(find.text('reg.i2p'), findsOneWidget);

    await tester.tap(find.byKey(const Key('delete-forum.i2p')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Delete addressbook entry'), findsOneWidget);

    await tester.tap(find.text('Cancel'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('forum.i2p'), findsOneWidget);

    await tester.tap(find.byKey(const Key('delete-forum.i2p')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byKey(const Key('confirm-delete-host')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('forum.i2p'), findsNothing);
    expect(find.text('reg.i2p'), findsOneWidget);
    expect(controller.hosts.any((e) => e.host == 'forum.i2p'), isFalse);
  });

  testWidgets('tunnels tab uses comfortable vertical spacing', (tester) async {
    tester.view.physicalSize = const Size(1500, 1800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final controller = AppController(demo: true);
    await controller.boot();
    await tester.pumpWidget(I2pdDesktopApp(controller: controller));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byIcon(Icons.alt_route_outlined));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('tunnel-row-irc-out')), findsOneWidget);
    expect(find.byKey(const Key('tunnel-row-website')), findsOneWidget);
    expect(find.byKey(const Key('tunnel-section-http')), findsOneWidget);
    final first = tester.getRect(find.byKey(const Key('tunnel-row-irc-out')));
    final second = tester.getRect(find.byKey(const Key('tunnel-row-website')));
    expect(second.top - first.bottom, greaterThan(8));

    final preset = find.byKey(const Key('apply-preset-http-server'));
    await tester.ensureVisible(preset);
    await tester.tap(preset);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Disabled website'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('tunnel-state-website')),
        matching: find.text('Disabled'),
      ),
      findsOneWidget,
    );
    expect(
      controller.tunnels.firstWhere((t) => t.name == 'website').enabled,
      isFalse,
    );

    await tester.tap(find.byKey(const Key('tunnel-row-website')));
    await tester.pump();
    final toggle = find.byKey(const Key('tunnel-enabled-website'));
    await tester.ensureVisible(toggle);
    await tester.tap(toggle);
    await tester.pump();
    final apply = find.byKey(const Key('apply-tunnel-website'));
    await tester.ensureVisible(apply);
    await tester.tap(apply);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Enabled website'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('tunnel-state-website')),
        matching: find.text('Enabled'),
      ),
      findsOneWidget,
    );
    expect(
      controller.tunnels.firstWhere((t) => t.name == 'website').enabled,
      isTrue,
    );
  });

  testWidgets('eepsites and key manager UI', (tester) async {
    tester.view.physicalSize = const Size(1400, 980);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final controller = AppController(demo: true);
    await controller.boot();
    await tester.pumpWidget(I2pdDesktopApp(controller: controller));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    await tester.tap(find.byIcon(Icons.language_outlined));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Eepsites'), findsWidgets);
    expect(find.text('Demo Site'), findsOneWidget);
    expect(find.text('Demo Proxy'), findsOneWidget);
    expect(find.text('Running'), findsWidgets);

    expect(find.text('Hits 12'), findsOneWidget);
    await tester.tap(find.byKey(const Key('edit-demo-site')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('eepsite-editor')), findsOneWidget);
    expect(find.byKey(const Key('studio-tree')), findsOneWidget);
    expect(find.byKey(const Key('eepsite-preview')), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    await tester.tap(find.byKey(const Key('edit-demo-proxy')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('eepsite-proxy-editor')), findsOneWidget);
    expect(find.byKey(const Key('rewrite-origin-edit')), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    await tester.tap(find.text('Keys'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('demo.dat'), findsOneWidget);
    expect(find.text('Generate Key File'), findsOneWidget);

    await tester.tap(find.byKey(const Key('generate-key')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.enterText(find.byKey(const Key('key-name')), 'blog');
    await tester.tap(find.byKey(const Key('confirm-generate-key')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('blog.dat'), findsOneWidget);

    await tester.tap(find.text('Sites'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byKey(const Key('create-eepsite')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.enterText(find.byKey(const Key('eepsite-name')), 'Notes');
    await tester.tap(find.byKey(const Key('confirm-create-eepsite')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Notes'), findsOneWidget);

    await tester.tap(find.byKey(const Key('delete-site-demo-site')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byKey(const Key('confirm-delete-site')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Demo Site'), findsNothing);
    expect(find.text('Notes'), findsOneWidget);
    expect(find.text('Demo Proxy'), findsOneWidget);
  });

  testWidgets('directory, presets, backup, and settings', (tester) async {
    tester.view.physicalSize = const Size(1500, 1800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final controller = AppController(demo: true);
    await controller.boot();
    await tester.pumpWidget(I2pdDesktopApp(controller: controller));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    await tester.tap(find.byIcon(Icons.explore_outlined));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('I2P Directory'), findsOneWidget);
    expect(find.text('notbob.i2p'), findsWidgets);

    await tester.enterText(
      find.byKey(const Key('directory-search')),
      'git.idk',
    );
    await tester.pump();
    expect(find.text('git.idk.i2p'), findsWidgets);
    expect(find.text('notbob.i2p'), findsNothing);

    await tester.tap(find.byIcon(Icons.alt_route_outlined));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('tunnel-preset-irc')), findsOneWidget);
    expect(find.byKey(const Key('tunnel-preset-http-server')), findsOneWidget);
    expect(find.text('HTTP Server'), findsOneWidget);
    expect(find.text('SAM / qBittorrent helper'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.settings_outlined));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Backup & Restore'), findsOneWidget);
    await tester.tap(find.byKey(const Key('accent-indigo')));
    await tester.pump();
    expect(controller.accent, 'indigo');
    await tester.ensureVisible(find.byKey(const Key('backup-passphrase')));
    await tester.enterText(
      find.byKey(const Key('backup-passphrase')),
      'demo-pass',
    );
    await tester.ensureVisible(find.byKey(const Key('backup-export')));
    await tester.tap(find.byKey(const Key('backup-export')));
    await tester.pump();
    expect(find.byKey(const Key('backup-status')), findsOneWidget);
    expect(find.text('Demo backup ready'), findsOneWidget);
  });

  testWidgets('reachability copy, route diagram, and preset highlight', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1500, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final controller = AppController(demo: true);
    await controller.boot();
    await tester.pumpWidget(I2pdDesktopApp(controller: controller));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(
      find.text('Reachable — peers can connect directly on port auto.'),
      findsOneWidget,
    );
    expect(find.text('In this state for 2m'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.byKey(const Key('tunnel-hud')),
      300,
      scrollable: find.descendant(
        of: find.byKey(const Key('dashboard-list')),
        matching: find.byType(Scrollable),
      ),
    );
    expect(find.byKey(const Key('tunnel-hud')), findsOneWidget);
    expect(find.byKey(const Key('hud-gauges')), findsOneWidget);
    expect(find.byKey(const Key('hud-sparkline')), findsOneWidget);
    expect(find.text('ACTIVE TUNNELS'), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const Key('hud-active-count'))).data,
      '3',
    );
    expect(find.text('74% success'), findsOneWidget);
    expect(find.text('THROUGHPUT (LAST 60s)'), findsOneWidget);
    expect(find.byKey(const Key('lane-inbound')), findsOneWidget);
    expect(find.byKey(const Key('lane-outbound')), findsOneWidget);
    expect(find.byKey(const Key('lane-transit')), findsOneWidget);
    expect(find.text('Inbound 1'), findsOneWidget);
    expect(find.text('Outbound 1'), findsOneWidget);
    expect(find.text('Transit 1'), findsOneWidget);
    expect(find.byKey(const Key('pool-established')), findsOneWidget);
    expect(find.byKey(const Key('pool-building')), findsOneWidget);
    expect(find.byKey(const Key('pool-expiring')), findsOneWidget);
    expect(find.textContaining('Click a ring to filter'), findsOneWidget);
    expect(find.textContaining('Top 8821'), findsOneWidget);

    await tester.ensureVisible(find.byKey(const Key('lane-inbound')));
    await tester.tap(find.byKey(const Key('lane-inbound')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byKey(const Key('hud-filter-list')), findsOneWidget);
    expect(find.byKey(const Key('route-4102')), findsOneWidget);
    expect(find.textContaining('1.25 KiB'), findsWidgets);
    expect(find.byKey(const Key('route-8821')), findsNothing);

    await tester.tap(find.byKey(const Key('lane-outbound')));
    await tester.pump();
    expect(find.byKey(const Key('route-8821')), findsOneWidget);
    expect(find.byKey(const Key('route-detail-8821')), findsOneWidget);
    expect(find.byKey(const Key('route-4102')), findsNothing);
    expect(find.textContaining('4.00 KiB'), findsWidgets);
    expect(find.textContaining('8821'), findsWidgets);
    expect(find.textContaining('Showing outbound'), findsOneWidget);

    controller.reachabilityLabel = 'Testing';
    controller.reachabilityExplanation = 'Testing inbound reachability (checking if peers can reach port 12345 directly; outbound tunnels already work if active).';
    controller.reachabilityDetail = 'In this state for 1m';
    controller.notifyListeners();
    await tester.pump();
    expect(find.textContaining('Testing inbound reachability'), findsOneWidget);

    controller.reachabilityLabel = 'Firewalled';
    controller.reachabilityExplanation = "Firewalled — outbound I2P works via introducers, but inbound port 18888 isn't directly reachable.";
    controller.reachabilityDetail = 'In this state for 8m';
    controller.diagnosticsStatus = 'Firewalled';
    controller.notifyListeners();
    await tester.pump();
    expect(find.textContaining('introducers'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.lan_outlined));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('nat-explanation')), findsOneWidget);
    expect(find.textContaining("isn't directly reachable"), findsWidgets);
    expect(find.byKey(const Key('perf-active-balanced')), findsOneWidget);

    await tester.ensureVisible(find.byKey(const Key('perf-fast')));
    await tester.tap(find.byKey(const Key('perf-fast')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Applied Fast'), findsOneWidget);
    expect(find.byKey(const Key('perf-active-fast')), findsOneWidget);
    expect(find.byKey(const Key('perf-active-balanced')), findsNothing);
    await reveal(tester, const Key('bandwidth-field'));
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('bandwidth-field')))
          .controller!
          .text,
      'X',
    );
    expect(controller.status.config.bandwidth, 'X');
    expect(controller.status.config.floodfill, isFalse);

    controller.status.config.bandwidth = 'P';
    controller.notifyListeners();
    await tester.pump();
    tester.state<ScrollableState>(networkScroller(tester)).position.jumpTo(0);
    await tester.pump();
    final presets = find.text('Performance presets', skipOffstage: false);
    await tester.ensureVisible(presets);
    await tester.pump();
    expect(
      find.byKey(const Key('perf-custom'), skipOffstage: false),
      findsOneWidget,
    );
    expect(find.byKey(const Key('perf-active-fast')), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('torrents tab shows compact cards, search, and add panel', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 2000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final controller = AppController(demo: true);
    await controller.boot();
    await tester.pumpWidget(I2pdDesktopApp(controller: controller));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byIcon(Icons.download_outlined));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Torrents'), findsWidgets);
    expect(find.byKey(const Key('torrents-tab-builtin')), findsNothing);
    expect(find.byKey(const Key('torrents-tab-external')), findsNothing);
    expect(find.text('Built-in I2P Torrents'), findsNothing);
    expect(find.text('External Clients'), findsNothing);
    expect(find.textContaining('BiglyBT'), findsNothing);
    expect(find.textContaining(r'Session\I2P\Enabled=true'), findsNothing);
    expect(find.text('+ Add torrent'), findsNothing);
    expect(find.widgetWithText(FilledButton, 'Add torrent'), findsNothing);
    expect(
      find.widgetWithText(OutlinedButton, 'Share a file or folder'),
      findsNothing,
    );
    expect(find.byKey(const Key('torrent-search')), findsOneWidget);
    expect(find.byKey(const Key('torrent-add-panel')), findsOneWidget);
    expect(find.text('Open a .torrent file'), findsOneWidget);
    expect(find.text('Paste an I2P magnet link'), findsOneWidget);
    expect(find.text('Share a file or folder'), findsOneWidget);
    expect(find.byKey(const Key('torrent-choose-file')), findsOneWidget);
    expect(find.byKey(const Key('torrent-add-magnet')), findsOneWidget);
    expect(find.byKey(const Key('torrent-choose-share')), findsOneWidget);
    expect(find.byKey(const Key('torrent-drop-open')), findsOneWidget);
    expect(find.byKey(const Key('torrent-drop-share')), findsOneWidget);
    expect(find.byKey(const Key('torrent-folder-change')), findsOneWidget);
    expect(find.textContaining('Saving to'), findsOneWidget);
    expect(find.text('Downloads'), findsOneWidget);
    expect(find.byKey(const Key('torrent-card-demo')), findsOneWidget);
    expect(find.byKey(const Key('sam-badge')), findsOneWidget);
    expect(find.textContaining('SAM ready'), findsOneWidget);
    expect(find.textContaining('I2P Guide'), findsOneWidget);
    expect(find.byKey(const Key('torrent-card-demo-update')), findsOneWidget);
    expect(find.byKey(const Key('torrent-card-demo-seed')), findsOneWidget);
    expect(find.byKey(const Key('torrent-card-demo-paused')), findsOneWidget);

    final demoCard = find.byKey(const Key('torrent-card-demo'));
    expect(controller.torrentExpanded('demo'), isFalse);
    expect(
      find.descendant(of: demoCard, matching: find.text('I2P Guide')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: demoCard, matching: find.text('Downloading')),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: demoCard,
        matching: find.byType(LinearProgressIndicator),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: demoCard, matching: find.text('42%')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: demoCard, matching: find.text('Pause')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: demoCard, matching: find.text('Remove')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: demoCard, matching: find.textContaining('Tracker')),
      findsNothing,
    );
    expect(
      find.descendant(of: demoCard, matching: find.text('Ratio')),
      findsNothing,
    );
    expect(
      find.descendant(
        of: find.byKey(const Key('torrent-card-demo-paused')),
        matching: find.text('Resume'),
      ),
      findsOneWidget,
    );

    final compactFirst = tester.getRect(demoCard);
    final compactSecond = tester.getRect(
      find.byKey(const Key('torrent-card-demo-update')),
    );
    expect(compactSecond.top - compactFirst.bottom, greaterThanOrEqualTo(8));
    expect(compactFirst.height, lessThan(92));

    await tester.enterText(find.byKey(const Key('torrent-search')), 'guide');
    await tester.pump();
    expect(find.text('I2P Guide'), findsOneWidget);
    expect(find.text('I2P Update 2.5.1'), findsNothing);
    expect(find.text('Desktop notes'), findsNothing);
    expect(find.text('Router handbook'), findsNothing);

    await tester.enterText(find.byKey(const Key('torrent-search')), '');
    await tester.pump();
    expect(find.text('I2P Update 2.5.1'), findsOneWidget);
    expect(find.text('Desktop notes'), findsOneWidget);

    await tester.tap(find.byKey(const Key('torrent-toggle-demo')));
    await tester.pump();
    expect(controller.torrentExpanded('demo'), isTrue);
    expect(
      find.descendant(of: demoCard, matching: find.text('Progress')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: demoCard, matching: find.text('Size')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: demoCard, matching: find.text('Peers')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: demoCard, matching: find.text('Download')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: demoCard, matching: find.text('Upload')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: demoCard, matching: find.text('Ratio')),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: demoCard,
        matching: find.textContaining('tracker2.postman.i2p'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: demoCard,
        matching: find.textContaining('Tracker not responding'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: demoCard, matching: find.text('Pause')),
      findsOneWidget,
    );
    final expandedFirst = tester.getRect(demoCard);
    expect(expandedFirst.height, greaterThan(compactFirst.height));

    await tester.tap(find.byIcon(Icons.dashboard_outlined));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byIcon(Icons.download_outlined));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(controller.torrentExpanded('demo'), isTrue);
    expect(
      find.descendant(
        of: find.byKey(const Key('torrent-card-demo')),
        matching: find.text('Ratio'),
      ),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const Key('torrent-toggle-demo')));
    await tester.pump();
    expect(controller.torrentExpanded('demo'), isFalse);
    expect(
      find.descendant(
        of: find.byKey(const Key('torrent-card-demo')),
        matching: find.text('Ratio'),
      ),
      findsNothing,
    );

    await tester.tap(find.byKey(const Key('torrent-pause-demo')));
    await tester.pump();
    expect(
      controller.torrents.firstWhere((item) => item['id'] == 'demo')['state'],
      'paused',
    );
    expect(
      find.descendant(
        of: find.byKey(const Key('torrent-card-demo')),
        matching: find.text('Resume'),
      ),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const Key('torrent-pause-demo')));
    await tester.pump();
    expect(
      controller.torrents.firstWhere((item) => item['id'] == 'demo')['state'],
      'downloading',
    );

    await tester.enterText(
      find.byKey(const Key('torrent-magnet-field')),
      'magnet:?xt=urn:btih:demo',
    );
    await tester.tap(find.byKey(const Key('torrent-add-magnet')));
    await tester.pump();
    expect(find.text('Magnet'), findsOneWidget);
    expect(find.text('Added magnet'), findsOneWidget);

    await tester.tap(find.byKey(const Key('torrent-choose-share')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.enterText(
      find.byKey(const Key('torrent-path-field')),
      '/tmp/shared-notes',
    );
    await tester.tap(find.byKey(const Key('torrent-path-confirm')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('shared-notes'), findsOneWidget);
    expect(find.text('Created torrent'), findsOneWidget);

    await tester.tap(find.byKey(const Key('torrent-choose-file')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.enterText(
      find.byKey(const Key('torrent-path-field')),
      '/tmp/demo.torrent',
    );
    await tester.tap(find.byKey(const Key('torrent-path-confirm')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Demo mode does not read torrent files'), findsOneWidget);

    await tester.tap(find.byKey(const Key('torrent-folder-change')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.enterText(
      find.byKey(const Key('torrent-path-field')),
      '/tmp/I2P-Torrents',
    );
    await tester.tap(find.byKey(const Key('torrent-path-confirm')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(controller.torrentDownloadDir, '/tmp/I2P-Torrents');
    expect(find.textContaining('/tmp/I2P-Torrents'), findsOneWidget);

    await tester.tap(find.byKey(const Key('torrent-remove-demo-paused')));
    await tester.pump();
    expect(find.byKey(const Key('torrent-card-demo-paused')), findsNothing);
    expect(
      controller.torrents.any((item) => item['id'] == 'demo-paused'),
      isFalse,
    );

    await tester.tap(find.byIcon(Icons.alt_route_outlined));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('HTTP Server'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('torrents tab sorts the list and keeps name search', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 2000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final controller = AppController(demo: true);
    await controller.boot();
    await tester.pumpWidget(I2pdDesktopApp(controller: controller));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byIcon(Icons.download_outlined));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byKey(const Key('torrent-sort')), findsOneWidget);
    expect(find.byKey(const Key('torrent-sort-reverse')), findsOneWidget);
    expect(find.text('Sort by'), findsOneWidget);
    final listRect = tester.getRect(find.byKey(const Key('torrents-list')));
    final sortLabelRect = tester.getRect(find.text('Sort by'));
    expect(sortLabelRect.top, greaterThanOrEqualTo(listRect.top + 4));
    expect(sortLabelRect.bottom, lessThanOrEqualTo(listRect.bottom));
    expect(_torrentCardOrder(tester), [
      'demo',
      'demo-update',
      'demo-seed',
      'demo-paused',
    ]);

    await _chooseTorrentSort(tester, 'Name');
    expect(_torrentCardOrder(tester), [
      'demo-seed',
      'demo',
      'demo-update',
      'demo-paused',
    ]);

    await tester.tap(find.byKey(const Key('torrent-sort-reverse')));
    await tester.pump();
    expect(_torrentCardOrder(tester), [
      'demo-paused',
      'demo-update',
      'demo',
      'demo-seed',
    ]);

    await _chooseTorrentSort(tester, 'Progress');
    expect(_torrentCardOrder(tester), [
      'demo-seed',
      'demo-paused',
      'demo',
      'demo-update',
    ]);

    await _chooseTorrentSort(tester, 'Status');
    expect(_torrentCardOrder(tester), [
      'demo',
      'demo-update',
      'demo-seed',
      'demo-paused',
    ]);

    await tester.enterText(find.byKey(const Key('torrent-search')), 'I2P');
    await tester.pump();
    expect(_torrentCardOrder(tester), ['demo', 'demo-update']);
    expect(find.text('Desktop notes'), findsNothing);
    expect(find.text('Router handbook'), findsNothing);

    await _chooseTorrentSort(tester, 'Progress');
    expect(_torrentCardOrder(tester), ['demo', 'demo-update']);

    await tester.tap(find.byKey(const Key('torrent-sort-reverse')));
    await tester.pump();
    expect(_torrentCardOrder(tester), ['demo-update', 'demo']);

    await tester.enterText(find.byKey(const Key('torrent-search')), '');
    await tester.pump();
    expect(_torrentCardOrder(tester), [
      'demo-update',
      'demo',
      'demo-paused',
      'demo-seed',
    ]);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('torrents drop targets add files and reject invalid drops', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 2000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final controller = AppController(demo: true);
    await controller.boot();
    await tester.pumpWidget(I2pdDesktopApp(controller: controller));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byIcon(Icons.download_outlined));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    final openDrop = tester.state<TorrentDropCardState>(
      find.byKey(const Key('torrent-drop-open')),
    );
    final shareDrop = tester.state<TorrentDropCardState>(
      find.byKey(const Key('torrent-drop-share')),
    );

    openDrop.debugSetHovering(true);
    await tester.pump();
    expect(find.byKey(const Key('torrent-drop-open-hint')), findsOneWidget);
    expect(find.text('Drop .torrent file here'), findsOneWidget);
    expect(find.byKey(const Key('torrent-drop-share-hint')), findsNothing);
    openDrop.debugSetHovering(false);
    await tester.pump();
    expect(find.text('Drop .torrent file here'), findsNothing);

    shareDrop.debugSetHovering(true);
    await tester.pump();
    expect(find.byKey(const Key('torrent-drop-share-hint')), findsOneWidget);
    expect(find.text('Drop file or folder to share'), findsOneWidget);
    expect(find.byKey(const Key('torrent-drop-open-hint')), findsNothing);
    shareDrop.debugSetHovering(false);
    await tester.pump();

    await openDrop.debugDrop(const [DroppedPath('/tmp/notes.txt')]);
    await tester.pump();
    expect(
      find.text('Drop a .torrent file. notes.txt cannot be added here.'),
      findsOneWidget,
    );

    await openDrop.debugDrop(const [
      DroppedPath('/tmp/folder', isDirectory: true),
    ]);
    await tester.pump();
    expect(
      find.text('Drop a .torrent file. folder cannot be added here.'),
      findsOneWidget,
    );

    await openDrop.debugDrop(const [DroppedPath('/tmp/demo.torrent')]);
    await tester.pump();
    expect(find.text('Demo mode does not read torrent files'), findsOneWidget);

    await shareDrop.debugDrop(const [
      DroppedPath('/tmp/shared-drop-notes', isDirectory: true),
    ]);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('shared-drop-notes'), findsOneWidget);
    expect(find.text('Created torrent'), findsOneWidget);

    await tester.tap(find.byKey(const Key('torrent-choose-file')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('torrent-path-field')), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    await tester.tap(find.byKey(const Key('torrent-choose-share')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('torrent-path-field')), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pump();

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('torrents right-click copies fields and exports metainfo', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 2000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final controller = AppController(demo: true);
    await controller.boot();
    await tester.pumpWidget(I2pdDesktopApp(controller: controller));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byIcon(Icons.download_outlined));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String?;
          return null;
        }
        if (call.method == 'Clipboard.getData') {
          return <String, dynamic>{'text': copied};
        }
        return null;
      },
    );
    addTearDown(() {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      );
    });

    expect(controller.torrentExpanded('demo'), isFalse);
    await tester.tap(
      find.byKey(const Key('torrent-card-demo')),
      buttons: kSecondaryButton,
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(controller.torrentExpanded('demo'), isFalse);
    expect(find.byKey(const Key('torrent-menu-copy-demo')), findsOneWidget);
    expect(find.text('Copy'), findsOneWidget);
    expect(find.byKey(const Key('torrent-export-demo')), findsOneWidget);
    expect(find.text('Export .torrent…'), findsOneWidget);

    await tester.tap(find.byKey(const Key('torrent-menu-copy-demo')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('torrent-copy-name-demo')), findsOneWidget);
    expect(find.byKey(const Key('torrent-copy-hash-demo')), findsOneWidget);
    expect(find.byKey(const Key('torrent-copy-magnet-demo')), findsOneWidget);

    await tester.tap(find.byKey(const Key('torrent-copy-name-demo')));
    await tester.pumpAndSettle();
    expect(copied, 'I2P Guide');
    expect(find.text('Copied name'), findsOneWidget);

    await tester.tap(
      find.byKey(const Key('torrent-card-demo')),
      buttons: kSecondaryButton,
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byKey(const Key('torrent-menu-copy-demo')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byKey(const Key('torrent-copy-hash-demo')));
    await tester.pumpAndSettle();
    expect(copied, 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa');
    expect(find.text('Copied info hash'), findsOneWidget);

    await tester.tap(
      find.byKey(const Key('torrent-card-demo')),
      buttons: kSecondaryButton,
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byKey(const Key('torrent-menu-copy-demo')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byKey(const Key('torrent-copy-magnet-demo')));
    await tester.pumpAndSettle();
    expect(
      copied,
      contains('magnet:?xt=urn:btih:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa'),
    );
    expect(find.text('Copied magnet link'), findsOneWidget);

    await tester.tap(
      find.byKey(const Key('torrent-card-demo')),
      buttons: kSecondaryButton,
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byKey(const Key('torrent-export-demo')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Export .torrent'), findsOneWidget);
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('torrent-path-field')))
          .controller!
          .text,
      contains('I2P Guide.torrent'),
    );
    await tester.tap(find.byKey(const Key('torrent-path-confirm')));
    await tester.pumpAndSettle();
    expect(find.text('Exported I2P Guide.torrent'), findsOneWidget);

    await tester.tap(
      find.byKey(const Key('torrent-card-demo-update')),
      buttons: kSecondaryButton,
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Export .torrent… (metadata pending)'), findsOneWidget);
    final pendingExport = tester.widget<MenuItemButton>(
      find.byKey(const Key('torrent-export-demo-update')),
    );
    expect(pendingExport.onPressed, isNull);
    expect(controller.torrentExpanded('demo-update'), isFalse);

    await tester.tap(find.byKey(const Key('torrent-toggle-demo')));
    await tester.pump();
    expect(controller.torrentExpanded('demo'), isTrue);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('nat-pmp toggle and gateway stay off until enabled', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final controller = AppController(demo: true);
    await controller.boot();
    await tester.pumpWidget(I2pdDesktopApp(controller: controller));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byIcon(Icons.lan_outlined));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    final toggle = find.byKey(const Key('natpmp-toggle'));
    await tester.ensureVisible(toggle);
    expect(tester.widget<SwitchListTile>(toggle).value, isFalse);
    expect(find.byKey(const Key('natpmp-gateway')), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('router-host')));
    expect(find.byKey(const Key('router-host')), findsOneWidget);

    await tester.enterText(find.byKey(const Key('router-host')), '203.0.113.9');
    await tester.pump();
    expect(find.byKey(const Key('host-manual-hint')), findsOneWidget);

    await tester.ensureVisible(toggle);
    await tester.tap(toggle);
    await tester.pump();
    expect(controller.settings.natpmp, isTrue);
    expect(find.byKey(const Key('host-manual-hint')), findsNothing);

    await tester.ensureVisible(find.byKey(const Key('natpmp-sync')));
    await tester.tap(find.byKey(const Key('natpmp-sync')));
    await tester.pump();
    expect(find.byKey(const Key('natpmp-resolved-gateway')), findsOneWidget);
    expect(find.textContaining('203.0.113.8'), findsWidgets);
    expect(find.textContaining('10.2.0.1'), findsWidgets);
    expect(find.textContaining('18888'), findsWidgets);
    expect(find.byKey(const Key('natpmp-renewed')), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('logs page can select and copy log text', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final controller = AppController(demo: true);
    await controller.boot();
    await tester.pumpWidget(I2pdDesktopApp(controller: controller));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byIcon(Icons.article_outlined));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byKey(const Key('log-selection')), findsOneWidget);
    expect(find.textContaining('Router ready'), findsWidgets);

    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String?;
          return null;
        }
        if (call.method == 'Clipboard.getData') {
          return <String, dynamic>{'text': copied};
        }
        return null;
      },
    );
    addTearDown(() {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      );
    });

    await tester.tap(find.byKey(const Key('log-export')));
    await tester.pump();
    expect(copied, contains('Router ready'));
    expect(find.text('Logs copied'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('tunnel hud idles after the stats transition', (tester) async {
    tester.view.physicalSize = const Size(980, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: TunnelVisualizer(
              tunnels: [
                LiveTunnel(direction: 'inbound', id: '1', state: 'established'),
              ],
              history: [
                BandwidthSample(t: 100, inboundBps: 1000, outboundBps: 500),
                BandwidthSample(t: 140, inboundBps: 2000, outboundBps: 800),
              ],
              inboundBps: 2000,
              outboundBps: 800,
              successRate: 96,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('96% success'), findsOneWidget);
    expect(find.text('ACTIVE TUNNELS'), findsOneWidget);
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('tunnel hud uses the dashboard card theme', (tester) async {
    tester.view.physicalSize = const Size(980, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    for (final theme in [AppTheme.light('teal'), AppTheme.dark('indigo')]) {
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: Scaffold(
            body: SingleChildScrollView(
              child: TunnelVisualizer(
                tunnels: [
                  LiveTunnel(
                    direction: 'inbound',
                    id: '1',
                    state: 'established',
                  ),
                ],
                successRate: 96,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      final card = tester.widget<Card>(find.byType(Card));
      expect(card.color, isNull);
      final material = tester.widget<Material>(
        find
            .descendant(of: find.byType(Card), matching: find.byType(Material))
            .first,
      );
      expect(material.color, theme.colorScheme.surfaceContainerLow);
      expect(find.text('Tunnel activity'), findsOneWidget);
      expect(
        tester.widget<Text>(find.text('Tunnel activity')).style?.color,
        isNot(const Color(0xFFE5E7EB)),
      );
    }
  });

  testWidgets('metrics tab shows unavailable values instead of placeholders', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final controller = AppController(demo: true);
    await controller.boot();
    await tester.pumpWidget(I2pdDesktopApp(controller: controller));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byIcon(Icons.bar_chart_outlined));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Metrics'), findsWidgets);
    expect(find.text('Downloaded'), findsOneWidget);
    expect(find.text('Uploaded'), findsOneWidget);
    expect(find.text('Bandwidth'), findsOneWidget);
    expect(find.text('Lifetime peers'), findsOneWidget);
    expect(find.text('Unavailable'), findsNWidgets(4));
    expect(find.text('Peer pool quality'), findsNothing);
    expect(find.text('Peer Quality'), findsOneWidget);
    expect(find.byKey(const Key('peer-quality-empty')), findsOneWidget);
    expect(find.text('Where router peers are'), findsOneWidget);
    expect(
      find.text('Countries of routers connected right now'),
      findsOneWidget,
    );
    expect(find.byKey(const Key('metrics-peers-active')), findsOneWidget);
    expect(find.byKey(const Key('metrics-peers-lifetime')), findsOneWidget);
    expect(find.text('Top countries'), findsOneWidget);
    expect(find.byKey(const Key('metrics-countries-empty')), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Uptime & NetDB'),
      400,
      scrollable: find
          .descendant(
            of: find.byKey(const Key('metrics-scroll')),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    expect(find.text('Bandwidth over time'), findsOneWidget);
    expect(find.byKey(const Key('metrics-bandwidth-empty')), findsOneWidget);
    expect(find.text('Tunnel health'), findsOneWidget);
    expect(find.text('Transport mix'), findsOneWidget);
    expect(find.text('Uptime & NetDB'), findsOneWidget);
    expect(find.text('18.4 GB'), findsNothing);
    expect(find.text('1,284'), findsNothing);
    expect(find.text('Germany'), findsNothing);
    expect(find.text('88%'), findsNothing);
    expect(find.text('2,914'), findsNothing);
  });

  testWidgets('metrics countries list scrolls and shows flags', (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    const names = [
      ('US', 'United States of America'),
      ('DE', 'Germany'),
      ('FR', 'France'),
      ('NL', 'Netherlands'),
      ('GB', 'United Kingdom'),
      ('CA', 'Canada'),
      ('SE', 'Sweden'),
      ('JP', 'Japan'),
      ('BR', 'Brazil'),
      ('AU', 'Australia'),
      ('IN', 'India'),
      ('PL', 'Poland'),
      ('ZZ', 'Unknown'),
    ];
    final controller = AppController(demo: true);
    await controller.boot();
    controller.metrics = MetricsSnapshot(
      countriesAvailable: true,
      countryTotal: 12,
      countries: [
        for (var i = 0; i < names.length; i++)
          CountryMetric(
            code: names[i].$1,
            name: names[i].$2,
            count: names.length - i,
          ),
      ],
    );
    await tester.pumpWidget(I2pdDesktopApp(controller: controller));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byIcon(Icons.bar_chart_outlined));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    await tester.tap(find.byKey(const Key('metrics-peers-lifetime')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Top countries'), findsOneWidget);
    expect(
      find.text('Countries of routers you have connected to'),
      findsOneWidget,
    );
    expect(find.byKey(const Key('metrics-countries-list')), findsOneWidget);
    expect(find.text('United States of America'), findsOneWidget);
    expect(find.byKey(const Key('metrics-country-flag-US')), findsOneWidget);
    expect(find.byKey(const Key('metrics-country-flag-DE')), findsOneWidget);
    expect(
      tester.widget(find.byKey(const Key('metrics-country-flag-US'))),
      isA<Image>(),
    );
    expect(find.text('Unknown'), findsNothing);

    await tester.drag(
      find.byKey(const Key('metrics-countries-list')),
      const Offset(0, -420),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Unknown'), findsOneWidget);
    expect(find.byKey(const Key('metrics-country-flag-ZZ')), findsOneWidget);
    expect(find.text('12 countries in total'), findsOneWidget);
  });

  testWidgets(
    'metrics country rows highlight share and bandwidth ranges switch',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      final controller = AppController(demo: true);
      await controller.boot();
      controller.metrics = MetricsSnapshot(
        activeCountriesAvailable: true,
        activeCountryTotal: 2,
        activePeersAvailable: true,
        activePeers: 10,
        activeCountries: [
          CountryMetric(
            code: 'DE',
            name: 'Germany',
            count: 6,
            lat: 51.1,
            lon: 10.4,
            mapped: true,
          ),
          CountryMetric(
            code: 'US',
            name: 'United States',
            count: 4,
            lat: 39.8,
            lon: -98.5,
            mapped: true,
          ),
        ],
        countriesAvailable: true,
        countryTotal: 2,
        countries: [
          CountryMetric(code: 'DE', name: 'Germany', count: 9),
          CountryMetric(code: 'US', name: 'United States', count: 7),
        ],
        downloadBps: 2048,
        uploadBps: 1024,
        bandwidthHistoryAvailable: true,
        bandwidthHistory1h: [
          BandwidthSample(t: now - 60, inboundBps: 1000, outboundBps: 400),
          BandwidthSample(t: now, inboundBps: 1800, outboundBps: 700),
        ],
        bandwidthHistory24h: [
          BandwidthSample(t: now - 3600, inboundBps: 900, outboundBps: 300),
          BandwidthSample(t: now, inboundBps: 1800, outboundBps: 700),
        ],
        bandwidthHistory7d: const [],
        trafficSplitAvailable: true,
        trafficWindowLabel: 'Last 24 hours',
        ownBytes: 900,
        transitBytes: 100,
        ownPercent: 90,
        transitPercent: 10,
        tunnelHealthAvailable: true,
        tunnelSuccessRate: 81,
        tunnelHealthLabel: 'Healthy',
        inboundTunnels: 3,
        outboundTunnels: 4,
        transitTunnels: 7,
        tunnelSuccessTrend: [
          TrendPoint(t: now - 60, value: 70),
          TrendPoint(t: now, value: 81),
        ],
        transportMixAvailable: true,
        connectedPeers: 10,
        ntcp2Peers: 6,
        ssu2Peers: 4,
        ipv4Peers: 8,
        ipv6Peers: 2,
        uptimeAvailable: true,
        uptimeMs: 125000,
        longestUptimeAvailable: true,
        longestUptimeMs: 200000,
        knownRoutersAvailable: true,
        knownRouters: 80,
        floodfillsAvailable: true,
        floodfills: 12,
        reachableOk: true,
        reachableLabel: 'OK',
        reachableHistoryAvailable: true,
        reachableOkPercent: 94,
        reachableHistoryLabel: 'Last 7 days',
      );
      await tester.pumpWidget(I2pdDesktopApp(controller: controller));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.byIcon(Icons.bar_chart_outlined));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Germany'), findsOneWidget);
      await tester.tap(find.byKey(const Key('metrics-country-row-DE')));
      await tester.pump();
      expect(find.text('6 · 60%'), findsOneWidget);
      expect(find.byKey(const Key('metrics-country-tooltip')), findsOneWidget);

      expect(find.text('Bandwidth over time'), findsOneWidget);
      expect(find.byKey(const Key('metrics-bandwidth-empty')), findsNothing);
      await tester.tap(find.byKey(const Key('metrics-range-7d')));
      await tester.pump();
      expect(find.byKey(const Key('metrics-bandwidth-empty')), findsOneWidget);
      expect(find.textContaining('7d chart'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.byKey(const Key('metrics-uptime-card')),
        300,
        scrollable: find
            .descendant(
              of: find.byKey(const Key('metrics-scroll')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      expect(find.text('Tunnel health'), findsOneWidget);
      expect(find.text('81%'), findsOneWidget);
      expect(find.text('Transport mix'), findsOneWidget);
      expect(find.text('Uptime & NetDB'), findsOneWidget);
      expect(find.text('Known routers'), findsOneWidget);
    },
  );

  test('parses i2pd log lines and falls back for raw text', () {
    final parsed = parseLogLine(
      '18:41:02@router/info - Router started, version 2.58.0',
    );
    expect(parsed.time, '18:41:02');
    expect(parsed.level, 'info');
    expect(parsed.component, 'router');
    expect(parsed.message, contains('Router started'));

    final warn = parseLogLine(
      '18:41:19@tunnel/warn - Build request expired (inbound), rebuilding',
      fallbackLevel: 'warn',
    );
    expect(warn.level, 'warn');
    expect(warn.component, 'tunnel');

    final fallback = parseLogLine('INFO Router ready', fallbackLevel: 'info');
    expect(fallback.message, contains('Router ready'));
    expect(fallback.level, 'info');

    final live = parseLogLine(
      '[22/Dec/2026:19:21:25 +0000]@777/warn - Profiling: No profile yet for peer',
      fallbackLevel: 'warn',
    );
    expect(live.time, '19:21:25');
    expect(live.level, 'warn');
    expect(live.component, 'Profiling');
    expect(live.message, contains('No profile yet'));
  });

  testWidgets('grouped sidebar, dashboard summaries, and live footer', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1500, 1100);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final controller = AppController(demo: true);
    await controller.boot();
    await tester.pumpWidget(I2pdDesktopApp(controller: controller));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('OVERVIEW'), findsOneWidget);
    expect(find.text('ROUTING'), findsOneWidget);
    expect(find.text('BROWSE'), findsOneWidget);
    expect(find.text('HOST & SHARE'), findsOneWidget);
    expect(find.byKey(const Key('sidebar-status-footer')), findsOneWidget);
    expect(find.text('Router ready'), findsWidgets);
    expect(find.textContaining('KB/s'), findsWidgets);
    expect(find.text('Local proxies'), findsOneWidget);
    expect(find.text('Hosted eepsites'), findsOneWidget);
    expect(find.text('Active torrents'), findsOneWidget);
    expect(find.text('Tunnel pools'), findsOneWidget);
    expect(find.text('Open Metrics →'), findsOneWidget);

    await tester.tap(find.byKey(const Key('nav-metrics')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Metrics'), findsWidgets);

    await tester.tap(find.byKey(const Key('nav-services')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('services-section')), findsOneWidget);
    expect(find.text('HTTP proxy'), findsOneWidget);
  });

  testWidgets('logs sidebar item has no count badge', (tester) async {
    tester.view.physicalSize = const Size(1500, 1100);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final controller = AppController(demo: true);
    await controller.boot();
    await tester.pumpWidget(I2pdDesktopApp(controller: controller));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(
      controller.logs.where(
        (line) => line.level == 'warn' || line.level == 'error',
      ),
      isNotEmpty,
    );
    expect(find.byKey(const Key('nav-logs')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('nav-logs')),
        matching: find.text('Logs'),
      ),
      findsOneWidget,
    );
    expect(find.byKey(const Key('nav-count-logs')), findsNothing);
    expect(
      find.descendant(
        of: find.byKey(const Key('nav-logs')),
        matching: find.byWidgetPredicate(
          (widget) => widget is Text && widget.data != 'Logs',
        ),
      ),
      findsNothing,
    );
    expect(find.byKey(const Key('nav-count-torrents')), findsOneWidget);
    expect(find.byKey(const Key('nav-count-eepsites')), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('addressbook table, source filters, and subscriptions rail', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1500, 1100);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final controller = AppController(demo: true);
    await controller.boot();
    await tester.pumpWidget(I2pdDesktopApp(controller: controller));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byKey(const Key('nav-addressbook')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('My addressbook  3'), findsOneWidget);
    expect(find.byKey(const Key('addressbook-source-local')), findsOneWidget);
    await tester.tap(find.byKey(const Key('addressbook-source-local')));
    await tester.pump();
    expect(find.text('forum.i2p'), findsOneWidget);
    expect(find.text('reg.i2p'), findsNothing);

    await tester.tap(find.byKey(const Key('addressbook-source-all')));
    await tester.pump();
    await tester.tap(find.text('forum.i2p'));
    await tester.pump();
    expect(find.text('Copy destination'), findsWidgets);
    expect(find.text('Subscriptions'), findsWidgets);
    expect(find.text('http://reg.i2p/hosts.txt'), findsOneWidget);

    await tester.tap(find.byKey(const Key('nav-directory')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('directory-search')), findsOneWidget);
  });

  testWidgets('logs console filters, pause, and settings unsaved banner', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1500, 1100);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final controller = AppController(demo: true);
    await controller.boot();
    await tester.pumpWidget(I2pdDesktopApp(controller: controller));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byKey(const Key('nav-logs')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Logs'), findsWidgets);
    expect(find.byKey(const Key('logs-following-pill')), findsOneWidget);
    expect(find.textContaining('Router started'), findsOneWidget);
    await tester.tap(find.byKey(const Key('logs-level-error')));
    await tester.pump();
    expect(find.textContaining('Failed to connect'), findsWidgets);
    expect(find.textContaining('Router started'), findsNothing);

    await tester.tap(find.byKey(const Key('logs-pause')));
    await tester.pump();
    expect(find.text('Resume live logs'), findsWidgets);
    expect(find.byKey(const Key('logs-resume-live')), findsOneWidget);

    await tester.tap(find.byKey(const Key('nav-settings')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Services & bridges'), findsOneWidget);
    await tester.enterText(
      find.byKey(const Key('service-listen-httpproxy')),
      '5555',
    );
    await tester.pump();
    expect(find.byKey(const Key('unsaved-changes-banner')), findsOneWidget);
    await tester.tap(find.byKey(const Key('unsaved-discard')));
    await tester.pump();
    expect(find.byKey(const Key('unsaved-changes-banner')), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('network tab shows save bar only after unsaved edits', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1500, 1100);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final controller = AppController(demo: true);
    await controller.boot();
    await tester.pumpWidget(I2pdDesktopApp(controller: controller));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    await tester.tap(find.byKey(const Key('nav-network')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Network'), findsWidgets);
    expect(find.byKey(const Key('recheck-route')), findsOneWidget);
    expect(find.byKey(const Key('unsaved-changes-banner')), findsNothing);
    expect(find.text('Save & restart'), findsNothing);
    expect(find.byKey(const Key('unsaved-save')), findsNothing);
    expect(find.byKey(const Key('unsaved-discard')), findsNothing);

    await tester.ensureVisible(find.byKey(const Key('router-host')));
    await tester.enterText(find.byKey(const Key('router-host')), '203.0.113.9');
    await tester.pump();

    expect(find.byKey(const Key('unsaved-changes-banner')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('unsaved-changes-banner')),
        matching: find.text(
          'Unsaved network changes. Saving restarts the router.',
        ),
      ),
      findsOneWidget,
    );
    expect(find.text('Save & restart'), findsOneWidget);
    expect(find.byKey(const Key('unsaved-save')), findsOneWidget);
    expect(find.byKey(const Key('unsaved-discard')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('unsaved-changes-banner')),
        matching: find.text('Save & restart'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const Key('unsaved-changes-banner')),
        matching: find.text('Discard'),
      ),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const Key('unsaved-discard')));
    await tester.pump();
    expect(find.byKey(const Key('unsaved-changes-banner')), findsNothing);
    expect(find.text('Save & restart'), findsNothing);
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('router-host')))
          .controller!
          .text,
      controller.status.config.host,
    );

    await tester.enterText(
      find.byKey(const Key('router-host')),
      '198.51.100.4',
    );
    await tester.pump();
    expect(find.byKey(const Key('unsaved-changes-banner')), findsOneWidget);
    expect(find.text('Save & restart'), findsOneWidget);

    await tester.tap(find.byKey(const Key('unsaved-save')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('unsaved-changes-banner')), findsNothing);
    expect(find.text('Save & restart'), findsNothing);
    expect(controller.status.config.host, '198.51.100.4');

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });
}
