import 'package:flutter_test/flutter_test.dart';
import 'package:i2pd_desktop/app_controller.dart';
import 'package:i2pd_desktop/main.dart';
import 'package:i2pd_desktop/models.dart';
import 'package:material_ui/material_ui.dart';

Future<AppController> _pumpBrowser(
  WidgetTester tester, {
  Size size = const Size(1280, 800),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  final controller = AppController(demo: true);
  await controller.boot();
  controller.setTheme(ThemeMode.dark);
  await tester.pumpWidget(I2pdDesktopApp(controller: controller));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
  await tester.tap(find.byKey(const Key('nav-browser')));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
  return controller;
}

void _expectNoOverflow(WidgetTester tester, String label) {
  final errors = <Object>[];
  dynamic ex;
  while ((ex = tester.takeException()) != null) {
    errors.add(ex);
  }
  expect(errors, isEmpty, reason: '$label overflowed: $errors');
}

Future<void> _reveal(WidgetTester tester, Finder finder) async {
  for (var step = 0; step < 24; step++) {
    if (finder.evaluate().isNotEmpty) {
      await tester.ensureVisible(finder.first);
      await tester.pump();
      return;
    }
    await tester.drag(
      find.byKey(const Key('browser-list')),
      const Offset(0, -240),
    );
    await tester.pump();
  }
  expect(finder, findsWidgets);
}

Finder _checkedRadio(String id) {
  return find.descendant(
    of: find.byKey(Key('browser-tile-$id')),
    matching: find.byIcon(Icons.radio_button_checked),
  );
}

void main() {
  test('desktop settings round-trip preferred browser id', () {
    final settings = DesktopSettings.fromJson({
      'browserId': 'custom-nyxt',
      'themeMode': 'dark',
    });
    expect(settings.browserId, 'custom-nyxt');
    expect(settings.toJson()['browserId'], 'custom-nyxt');
    expect(
      DesktopSettings.fromJson(settings.toJson()).browserId,
      'custom-nyxt',
    );
  });

  test('qutebrowser isolation matches launcher basename checks', () {
    expect(
      BrowserInfo(
        id: 'qutebrowser',
        name: 'qutebrowser',
        kind: 'generic',
      ).isolatesProxy,
      isTrue,
    );
    expect(
      BrowserInfo(
        id: 'custom-qute',
        name: 'Lab browser',
        kind: 'generic',
        path: '/usr/bin/qutebrowser',
      ).isolatesProxy,
      isTrue,
    );
    expect(
      BrowserInfo(
        id: 'custom-epiphany',
        name: 'GNOME Web',
        kind: 'generic',
        path: '/opt/qutebrowser-tools/epiphany',
      ).isolatesProxy,
      isFalse,
    );
  });

  testWidgets(
    'browser page shows source badges, engine family, and custom form',
    (tester) async {
      await _pumpBrowser(tester);

      expect(find.text('Detected browsers'), findsOneWidget);
      expect(find.text('Firefox'), findsWidgets);
      expect(find.text('LibreWolf'), findsOneWidget);
      expect(find.text('Zen Browser'), findsOneWidget);
      expect(find.text('Native'), findsWidgets);
      expect(find.text('Flatpak'), findsWidgets);
      await _reveal(tester, find.text('Brave'));
      expect(find.text('Brave'), findsOneWidget);
      expect(find.text('Chromium'), findsWidgets);
      await _reveal(tester, find.byKey(const Key('browser-tile-qutebrowser')));
      expect(find.text('qutebrowser'), findsOneWidget);
      expect(find.text('Discovered'), findsOneWidget);
      expect(find.text('Generic'), findsWidgets);
      await _reveal(tester, find.byKey(const Key('browser-tile-custom-nyxt')));
      expect(find.text('Nyxt'), findsWidgets);
      expect(find.text('Custom'), findsWidgets);
      await _reveal(tester, find.byKey(const Key('custom-browser-card')));
      expect(find.byKey(const Key('custom-browser-card')), findsOneWidget);
      expect(find.byKey(const Key('custom-browser-name')), findsOneWidget);
      expect(find.byKey(const Key('custom-browser-target')), findsOneWidget);
      expect(find.byKey(const Key('custom-browser-save')), findsOneWidget);
      _expectNoOverflow(tester, 'browser desktop');
    },
  );

  testWidgets('generic browsers warn that proxy isolation is limited', (
    tester,
  ) async {
    await _pumpBrowser(tester);
    expect(
      find.byKey(const Key('generic-browser-isolation-warning')),
      findsNothing,
    );

    await _reveal(tester, find.byKey(const Key('browser-tile-qutebrowser')));
    expect(
      find.byKey(const Key('browser-isolation-qutebrowser')),
      findsNothing,
    );

    await _reveal(tester, find.byKey(const Key('browser-tile-custom-nyxt')));
    expect(
      find.byKey(const Key('browser-isolation-custom-nyxt')),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const Key('browser-tile-custom-nyxt')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    await tester.drag(
      find.byKey(const Key('browser-list')),
      const Offset(0, 1600),
    );
    await tester.pump();
    expect(
      find.byKey(const Key('generic-browser-isolation-warning')),
      findsOneWidget,
    );
    expect(
      find.textContaining('does not enforce full proxy or DNS isolation'),
      findsOneWidget,
    );
  });

  testWidgets('custom browser can be saved into the picker', (tester) async {
    final controller = await _pumpBrowser(tester);

    await _reveal(tester, find.byKey(const Key('custom-browser-name')));
    await tester.enterText(
      find.byKey(const Key('custom-browser-name')),
      'Lab Firefox',
    );
    await tester.enterText(
      find.byKey(const Key('custom-browser-target')),
      '/opt/lab/firefox',
    );
    await tester.ensureVisible(find.byKey(const Key('custom-browser-save')));
    await tester.tap(find.byKey(const Key('custom-browser-save')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(
      controller.customBrowsers.any((b) => b.name == 'Lab Firefox'),
      isTrue,
    );
    await tester.drag(
      find.byKey(const Key('browser-list')),
      const Offset(0, 1200),
    );
    await tester.pump();
    await _reveal(tester, find.text('Lab Firefox'));
    expect(find.text('Lab Firefox'), findsWidgets);
    expect(
      controller.browsers.any(
        (b) => b.name == 'Lab Firefox' && b.source == 'custom',
      ),
      isTrue,
    );
  });

  testWidgets('browser page stays overflow-free at compact size', (
    tester,
  ) async {
    await _pumpBrowser(tester, size: const Size(820, 680));
    expect(find.text('Launch I2P Browser'), findsOneWidget);
    await _reveal(tester, find.byKey(const Key('custom-browser-card')));
    expect(find.byKey(const Key('custom-browser-card')), findsOneWidget);
    _expectNoOverflow(tester, 'browser compact 820x680');

    await tester.drag(
      find.byKey(const Key('browser-list')),
      const Offset(0, -400),
    );
    await tester.pump();
    _expectNoOverflow(tester, 'browser compact scrolled');
  });

  testWidgets('changing the browser persists across tab switches', (
    tester,
  ) async {
    final controller = await _pumpBrowser(tester);
    expect(controller.selectedBrowserId, 'firefox');
    expect(_checkedRadio('firefox'), findsOneWidget);

    await tester.tap(find.byKey(const Key('browser-tile-librewolf')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(controller.settings.browserId, 'librewolf');
    expect(controller.selectedBrowserId, 'librewolf');
    expect(_checkedRadio('librewolf'), findsOneWidget);

    await tester.tap(find.byKey(const Key('nav-dashboard')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byKey(const Key('nav-browser')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(controller.selectedBrowserId, 'librewolf');
    expect(_checkedRadio('librewolf'), findsOneWidget);
    expect(_checkedRadio('firefox'), findsNothing);
  });

  testWidgets(
    'saved custom, discovered, and flatpak browsers restore on open',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      for (final id in ['custom-nyxt', 'qutebrowser', 'zen']) {
        final controller = AppController(demo: true);
        await controller.boot();
        controller.settings.browserId = id;
        controller.setTheme(ThemeMode.dark);
        await tester.pumpWidget(I2pdDesktopApp(controller: controller));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        await tester.tap(find.byKey(const Key('nav-browser')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        expect(controller.selectedBrowserId, id);
        await _reveal(tester, find.byKey(Key('browser-tile-$id')));
        expect(_checkedRadio(id), findsOneWidget);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      }
    },
  );
}
