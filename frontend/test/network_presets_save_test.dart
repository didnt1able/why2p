import 'package:flutter_test/flutter_test.dart';
import 'package:i2pd_desktop/app_controller.dart';
import 'package:i2pd_desktop/main.dart';
import 'package:material_ui/material_ui.dart';

Finder _networkScroller(WidgetTester tester) {
  return find.descendant(
    of: find.byKey(const Key('network-list')),
    matching: find.byType(Scrollable),
  );
}

Future<void> _reveal(WidgetTester tester, Key key) async {
  final target = find.byKey(key);
  for (var step = 0; step < 20; step++) {
    if (target.hitTestable().evaluate().isNotEmpty) return;
    await tester.drag(_networkScroller(tester), const Offset(0, -420));
    await tester.pump(const Duration(milliseconds: 40));
  }
  expect(target.hitTestable(), findsOneWidget);
}

Future<AppController> _openNetwork(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1500, 2400);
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
  return controller;
}

Future<void> _applyPreset(WidgetTester tester, String id) async {
  final button = find.byKey(Key('perf-$id'));
  await tester.ensureVisible(button);
  await tester.tap(button);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

void _expectPreset(
  WidgetTester tester,
  AppController controller, {
  required String id,
  required String bandwidth,
  required String share,
  required bool notransit,
  required bool floodfill,
}) {
  expect(
    find.byKey(Key('perf-active-$id'), skipOffstage: false),
    findsOneWidget,
  );
  expect(controller.status.config.bandwidth, bandwidth);
  expect(controller.status.config.share, int.parse(share));
  expect(controller.status.config.notransit, notransit);
  expect(controller.status.config.floodfill, floodfill);
  expect(
    tester
        .widget<TextField>(find.byKey(const Key('bandwidth-field')))
        .controller!
        .text,
    bandwidth,
  );
  expect(
    tester.widget<TextField>(find.byKey(const Key('share-field'))).controller!.text,
    share,
  );
  expect(
    tester.widget<SwitchListTile>(find.byKey(const Key('notransit-switch'))).value,
    notransit,
  );
  expect(
    tester.widget<SwitchListTile>(find.byKey(const Key('floodfill-switch'))).value,
    floodfill,
  );
}

void main() {
  const presets = [
    (
      id: 'stealth',
      name: 'Stealth',
      bandwidth: '256',
      share: '40',
      notransit: true,
      floodfill: false,
    ),
    (
      id: 'balanced',
      name: 'Balanced',
      bandwidth: 'L',
      share: '100',
      notransit: false,
      floodfill: false,
    ),
    (
      id: 'fast',
      name: 'Fast',
      bandwidth: 'X',
      share: '100',
      notransit: false,
      floodfill: false,
    ),
    (
      id: 'floodfill',
      name: 'High-Share / Floodfill',
      bandwidth: 'X',
      share: '100',
      notransit: false,
      floodfill: true,
    ),
  ];

  for (final preset in presets) {
    testWidgets('performance preset ${preset.id} applies and survives refresh', (
      tester,
    ) async {
      final controller = await _openNetwork(tester);

      await _applyPreset(tester, preset.id);
      expect(find.text('Applied ${preset.name}'), findsOneWidget);
      expect(find.byKey(Key('perf-active-${preset.id}')), findsOneWidget);
      await _reveal(tester, const Key('bandwidth-field'));
      await _reveal(tester, const Key('share-field'));
      await _reveal(tester, const Key('notransit-switch'));
      await _reveal(tester, const Key('floodfill-switch'));
      _expectPreset(
        tester,
        controller,
        id: preset.id,
        bandwidth: preset.bandwidth,
        share: preset.share,
        notransit: preset.notransit,
        floodfill: preset.floodfill,
      );
      expect(find.byKey(const Key('unsaved-changes-banner')), findsNothing);

      controller.notifyListeners();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(
        find.byKey(Key('perf-active-${preset.id}'), skipOffstage: false),
        findsOneWidget,
      );
      await _reveal(tester, const Key('bandwidth-field'));
      await _reveal(tester, const Key('share-field'));
      await _reveal(tester, const Key('notransit-switch'));
      await _reveal(tester, const Key('floodfill-switch'));
      _expectPreset(
        tester,
        controller,
        id: preset.id,
        bandwidth: preset.bandwidth,
        share: preset.share,
        notransit: preset.notransit,
        floodfill: preset.floodfill,
      );

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 1));
    });
  }

  testWidgets('network Save & restart hides the banner after a host edit', (
    tester,
  ) async {
    final controller = await _openNetwork(tester);
    await _reveal(tester, const Key('router-host'));
    await tester.enterText(find.byKey(const Key('router-host')), '203.0.113.9');
    await tester.pump();
    expect(find.byKey(const Key('unsaved-changes-banner')), findsOneWidget);

    await tester.tap(find.byKey(const Key('unsaved-save')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('unsaved-changes-banner')), findsNothing);
    expect(controller.status.config.host, '203.0.113.9');

    controller.notifyListeners();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('unsaved-changes-banner')), findsNothing);
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('router-host')))
          .controller!
          .text,
      '203.0.113.9',
    );

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('settings Save & restart hides the banner after a service edit', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1500, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final controller = AppController(demo: true);
    await controller.boot();
    await tester.pumpWidget(I2pdDesktopApp(controller: controller));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byKey(const Key('nav-settings')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    await tester.enterText(
      find.byKey(const Key('service-listen-httpproxy')),
      '5555',
    );
    await tester.pump();
    expect(find.byKey(const Key('unsaved-changes-banner')), findsOneWidget);

    await tester.tap(find.byKey(const Key('unsaved-save')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('unsaved-changes-banner')), findsNothing);
    expect(controller.status.config.httpproxy.port, 5555);
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('service-listen-httpproxy')))
          .controller!
          .text,
      '5555',
    );

    controller.notifyListeners();
    await tester.pump();
    expect(find.byKey(const Key('unsaved-changes-banner')), findsNothing);
    expect(controller.status.config.httpproxy.port, 5555);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });
}
