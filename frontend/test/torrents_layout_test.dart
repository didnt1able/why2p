import 'package:flutter_test/flutter_test.dart';
import 'package:i2pd_desktop/app_controller.dart';
import 'package:i2pd_desktop/main.dart';
import 'package:material_ui/material_ui.dart';

Future<void> _openTorrents(WidgetTester tester, AppController controller) async {
  await tester.pumpWidget(I2pdDesktopApp(controller: controller));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
  await tester.tap(find.byIcon(Icons.download_outlined));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

void main() {
  testWidgets('settings switches all three torrents layouts', (tester) async {
    tester.view.physicalSize = const Size(1440, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final controller = AppController(demo: true);
    await controller.boot();
    await tester.pumpWidget(I2pdDesktopApp(controller: controller));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    await tester.tap(find.byIcon(Icons.settings_outlined));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('torrents-layout-setting')), findsOneWidget);

    await tester.ensureVisible(find.byKey(const Key('torrents-layout-side')));
    await tester.tap(find.byKey(const Key('torrents-layout-side')));
    await tester.pump();
    expect(controller.torrentsLayout, 'side');

    await tester.tap(find.byIcon(Icons.download_outlined));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('torrents-layout-side')), findsOneWidget);
    expect(find.byKey(const Key('torrent-inspector')), findsOneWidget);

    await tester.tap(find.byIcon(Icons.settings_outlined));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.ensureVisible(find.byKey(const Key('torrents-layout-rail')));
    await tester.tap(find.byKey(const Key('torrents-layout-rail')));
    await tester.pump();
    expect(controller.torrentsLayout, 'rail');

    await tester.tap(find.byIcon(Icons.download_outlined));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('torrents-layout-rail')), findsOneWidget);
    expect(find.byKey(const Key('torrent-filter-rail')), findsOneWidget);

    await tester.tap(find.byIcon(Icons.settings_outlined));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.ensureVisible(find.byKey(const Key('torrents-layout-classic')));
    await tester.tap(find.byKey(const Key('torrents-layout-classic')));
    await tester.pump();
    expect(controller.torrentsLayout, 'classic');
  });

  testWidgets('inspector tabs, filters, and remove dialog work', (tester) async {
    tester.view.physicalSize = const Size(1440, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final controller = AppController(demo: true);
    await controller.boot();
    await _openTorrents(tester, controller);

    await tester.tap(find.byKey(const Key('torrent-tab-files')));
    await tester.pump();
    expect(find.textContaining('SHA512SUMS'), findsWidgets);

    await tester.tap(find.byKey(const Key('torrent-tab-peers')));
    await tester.pump();
    expect(find.textContaining('I2PSnark'), findsWidgets);

    await tester.tap(find.byKey(const Key('torrent-tab-trackers')));
    await tester.pump();
    expect(find.byKey(const Key('torrent-reannounce')), findsOneWidget);

    await tester.tap(find.byKey(const Key('torrent-tab-pieces')));
    await tester.pump();
    expect(find.textContaining('Pieces'), findsWidgets);
    expect(find.byKey(const Key('torrent-piece-map-bar')), findsOneWidget);

    await tester.tap(find.byKey(const Key('torrent-tab-limits')));
    await tester.pump();
    expect(find.byKey(const Key('torrent-sequential')), findsOneWidget);

    await tester.tap(find.byKey(const Key('torrent-filter-paused')));
    await tester.pump();
    expect(find.byKey(const Key('torrent-card-demo-paused')), findsOneWidget);
    expect(find.byKey(const Key('torrent-card-demo')), findsNothing);

    await tester.ensureVisible(find.byKey(const Key('torrent-category-Media')));
    await tester.tap(find.byKey(const Key('torrent-category-Media')));
    await tester.pump();
    expect(find.byKey(const Key('torrent-card-demo-paused')), findsOneWidget);
    expect(find.byKey(const Key('torrent-card-demo')), findsNothing);

    controller.setTorrentsLayout('rail');
    await tester.pump();
    await tester.tap(find.byKey(const Key('torrent-filter-all')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('torrent-tracker-http://opentracker.dg2.i2p/a')));
    await tester.pump();
    expect(find.byKey(const Key('torrent-card-demo-seed')), findsOneWidget);
    expect(find.byKey(const Key('torrent-card-demo')), findsNothing);

    await tester.tap(find.byKey(const Key('torrent-card-demo-seed')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('torrent-remove-selected')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('torrent-remove-delete-files')), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pump();
  });

  testWidgets('torrent layouts stay overflow-free at compact widths', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(980, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final controller = AppController(demo: true);
    await controller.boot();
    await _openTorrents(tester, controller);
    expect(tester.takeException(), isNull);

    controller.setTorrentsLayout('side');
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('torrents-layout-side')), findsOneWidget);

    controller.setTorrentsLayout('rail');
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('torrents-layout-rail')), findsOneWidget);
  });
}
