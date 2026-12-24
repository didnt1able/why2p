import 'package:flutter_test/flutter_test.dart';
import 'package:i2pd_desktop/app_controller.dart';
import 'package:i2pd_desktop/main.dart';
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

void main() {
  testWidgets('browser page shows source badges, engine family, and custom form', (
    tester,
  ) async {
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

    expect(controller.customBrowsers.any((b) => b.name == 'Lab Firefox'), isTrue);
    await tester.drag(find.byKey(const Key('browser-list')), const Offset(0, 1200));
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

  testWidgets('browser page stays overflow-free at compact size', (tester) async {
    await _pumpBrowser(tester, size: const Size(820, 680));
    expect(find.text('Launch I2P Browser'), findsOneWidget);
    await _reveal(tester, find.byKey(const Key('custom-browser-card')));
    expect(find.byKey(const Key('custom-browser-card')), findsOneWidget);
    _expectNoOverflow(tester, 'browser compact 820x680');

    await tester.drag(find.byKey(const Key('browser-list')), const Offset(0, -400));
    await tester.pump();
    _expectNoOverflow(tester, 'browser compact scrolled');
  });
}
