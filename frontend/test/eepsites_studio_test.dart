import 'package:flutter_test/flutter_test.dart';
import 'package:i2pd_desktop/app_controller.dart';
import 'package:i2pd_desktop/main.dart';
import 'package:material_ui/material_ui.dart';

Future<void> _openEepsites(WidgetTester tester, Size size) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final controller = AppController(demo: true);
  await controller.boot();
  await tester.pumpWidget(I2pdDesktopApp(controller: controller));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
  await tester.tap(find.byKey(const Key('nav-eepsites')));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

void main() {
  testWidgets('site studio master-detail selection, search, and filters', (
    tester,
  ) async {
    await _openEepsites(tester, const Size(1500, 1100));
    expect(find.byKey(const Key('eepsite-search')), findsOneWidget);
    expect(find.byKey(const Key('filter-all')), findsOneWidget);
    expect(find.byKey(const Key('site-row-field-notes')), findsOneWidget);
    expect(find.text('Field Notes'), findsWidgets);

    await tester.tap(find.byKey(const Key('site-row-why2p-docs')));
    await tester.pump();
    expect(find.text('why2p Docs'), findsWidgets);

    await tester.enterText(find.byKey(const Key('eepsite-search')), 'chibi');
    await tester.pump();
    expect(find.byKey(const Key('site-row-chibisafe')), findsOneWidget);
    expect(find.byKey(const Key('site-row-field-notes')), findsNothing);

    await tester.enterText(find.byKey(const Key('eepsite-search')), '');
    await tester.pump();
    await tester.tap(find.byKey(const Key('filter-proxy')));
    await tester.pump();
    expect(find.byKey(const Key('site-row-chibisafe')), findsOneWidget);
    expect(find.byKey(const Key('site-row-stats-dashboard')), findsOneWidget);
    expect(find.byKey(const Key('site-row-iso-mirror')), findsNothing);

    await tester.tap(find.byKey(const Key('filter-static')));
    await tester.pump();
    expect(find.byKey(const Key('site-row-iso-mirror')), findsOneWidget);
    expect(find.byKey(const Key('site-row-chibisafe')), findsNothing);
  });

  testWidgets('inspector exposes all five tabs', (tester) async {
    await _openEepsites(tester, const Size(1500, 1100));
    expect(find.byKey(const Key('inspector-tab-overview')), findsOneWidget);
    expect(find.textContaining('Tunnel health'), findsWidgets);
    expect(find.byKey(const Key('eepsite-status-strip')), findsOneWidget);

    await tester.tap(find.byKey(const Key('inspector-tab-files')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('eepsite-editor')), findsOneWidget);
    expect(find.byKey(const Key('studio-tree')), findsOneWidget);

    await tester.tap(find.byKey(const Key('inspector-tab-logs')));
    await tester.pump();
    expect(find.text('Access log'), findsWidgets);
    expect(find.text('Pause'), findsOneWidget);

    await tester.tap(find.byKey(const Key('inspector-tab-domain')));
    await tester.pump();
    expect(find.text('Vanity .i2p name'), findsOneWidget);
    expect(find.text('Export / backup .dat'), findsOneWidget);

    await tester.tap(find.byKey(const Key('inspector-tab-settings')));
    await tester.pump();
    expect(find.byKey(const Key('setting-directory-listing')), findsOneWidget);
    expect(find.byKey(const Key('setting-read-only')), findsOneWidget);
    expect(
      find.byKey(const Key('save-eepsite-settings'), skipOffstage: false),
      findsOneWidget,
    );
  });

  testWidgets('site studio has no RenderFlex overflow at common widths', (
    tester,
  ) async {
    for (final size in [
      const Size(980, 900),
      const Size(1280, 900),
      const Size(1600, 1000),
    ]) {
      await _openEepsites(tester, size);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byKey(const Key('inspector-tab-files')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(tester.takeException(), isNull);
      await tester.tap(find.byKey(const Key('inspector-tab-settings')));
      await tester.pump();
      expect(tester.takeException(), isNull);
    }
  });
}
