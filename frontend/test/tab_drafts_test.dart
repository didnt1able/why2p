import 'package:flutter_test/flutter_test.dart';
import 'package:i2pd_desktop/app_controller.dart';
import 'package:i2pd_desktop/main.dart';
import 'package:material_ui/material_ui.dart';

Future<AppController> _pumpApp(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1500, 1600);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  final controller = AppController(demo: true);
  await controller.boot();
  await tester.pumpWidget(I2pdDesktopApp(controller: controller));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
  return controller;
}

Future<void> _openNav(WidgetTester tester, String id) async {
  await tester.tap(find.byKey(Key('nav-$id')));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

String _fieldText(WidgetTester tester, Key key) {
  return tester.widget<TextField>(find.byKey(key)).controller?.text ?? '';
}

Finder _networkScroller(WidgetTester tester) {
  final nodes = find
      .descendant(
        of: find.byKey(const Key('network-list')),
        matching: find.byType(Scrollable),
      )
      .evaluate();
  Element? vertical;
  var height = 0.0;
  for (final element in nodes) {
    final state = (element as StatefulElement).state;
    if (state is! ScrollableState) continue;
    if (state.position.axis != Axis.vertical) continue;
    final box = element.renderObject;
    if (box is RenderBox && box.hasSize && box.size.height > height) {
      height = box.size.height;
      vertical = element;
    }
  }
  expect(vertical, isNotNull);
  return find.byElementPredicate((element) => identical(element, vertical));
}

Future<void> _revealNetwork(WidgetTester tester, Key key) async {
  final target = find.byKey(key);
  for (var step = 0; step < 20; step++) {
    if (target.hitTestable().evaluate().isNotEmpty) return;
    await tester.drag(_networkScroller(tester), const Offset(0, -420));
    await tester.pump(const Duration(milliseconds: 40));
  }
  expect(target.hitTestable(), findsOneWidget);
}

void main() {
  testWidgets('unsaved Network edits survive a tab switch', (tester) async {
    final controller = await _pumpApp(tester);
    await _openNav(tester, 'network');

    await tester.ensureVisible(find.byKey(const Key('router-host')));
    await tester.enterText(find.byKey(const Key('router-host')), '203.0.113.9');
    await tester.pump();
    expect(find.byKey(const Key('unsaved-changes-banner')), findsOneWidget);

    await _openNav(tester, 'dashboard');
    await _openNav(tester, 'network');

    expect(find.byKey(const Key('unsaved-changes-banner')), findsOneWidget);
    expect(_fieldText(tester, const Key('router-host')), '203.0.113.9');
    expect(controller.status.config.host, isNot('203.0.113.9'));
    expect(controller.networkDraft, isNotNull);
  });

  testWidgets('Network discard after a tab switch clears the draft', (
    tester,
  ) async {
    final controller = await _pumpApp(tester);
    await _openNav(tester, 'network');
    final savedHost = controller.status.config.host;

    await tester.ensureVisible(find.byKey(const Key('router-host')));
    await tester.enterText(find.byKey(const Key('router-host')), '203.0.113.9');
    await tester.pump();

    await _openNav(tester, 'logs');
    await _openNav(tester, 'network');
    expect(_fieldText(tester, const Key('router-host')), '203.0.113.9');

    await tester.tap(find.byKey(const Key('unsaved-discard')));
    await tester.pump();
    expect(find.byKey(const Key('unsaved-changes-banner')), findsNothing);
    expect(_fieldText(tester, const Key('router-host')), savedHost);
    expect(controller.networkDraft, isNull);

    await _openNav(tester, 'dashboard');
    await _openNav(tester, 'network');
    expect(find.byKey(const Key('unsaved-changes-banner')), findsNothing);
    expect(_fieldText(tester, const Key('router-host')), savedHost);
  });

  testWidgets('Network save after a tab switch clears the draft', (
    tester,
  ) async {
    final controller = await _pumpApp(tester);
    await _openNav(tester, 'network');

    await tester.ensureVisible(find.byKey(const Key('router-host')));
    await tester.enterText(find.byKey(const Key('router-host')), '198.51.100.4');
    await tester.pump();

    await _openNav(tester, 'dashboard');
    await _openNav(tester, 'network');
    expect(_fieldText(tester, const Key('router-host')), '198.51.100.4');

    await tester.tap(find.byKey(const Key('unsaved-save')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('unsaved-changes-banner')), findsNothing);
    expect(controller.status.config.host, '198.51.100.4');
    expect(controller.networkDraft, isNull);

    await _openNav(tester, 'metrics');
    await _openNav(tester, 'network');
    expect(find.byKey(const Key('unsaved-changes-banner')), findsNothing);
    expect(_fieldText(tester, const Key('router-host')), '198.51.100.4');
  });

  testWidgets('unsaved Network switches survive a tab switch', (tester) async {
    await _pumpApp(tester);
    await _openNav(tester, 'network');

    await _revealNetwork(tester, const Key('floodfill-switch'));
    final before = tester
        .widget<SwitchListTile>(find.byKey(const Key('floodfill-switch')))
        .value;
    await tester.tap(find.byKey(const Key('floodfill-switch')));
    await tester.pump();
    expect(find.byKey(const Key('unsaved-changes-banner')), findsOneWidget);

    await _openNav(tester, 'dashboard');
    await _openNav(tester, 'network');

    await _revealNetwork(tester, const Key('floodfill-switch'));
    expect(
      tester
          .widget<SwitchListTile>(find.byKey(const Key('floodfill-switch')))
          .value,
      !before,
    );
    expect(find.byKey(const Key('unsaved-changes-banner')), findsOneWidget);
  });

  testWidgets('unsaved Tunnels edits survive a tab switch', (tester) async {
    final controller = await _pumpApp(tester);
    await _openNav(tester, 'tunnels');

    await tester.tap(find.byKey(const Key('tunnel-row-irc-out')));
    await tester.pump();
    await tester.enterText(find.byKey(const Key('tunnel-field-port')), '7000');
    await tester.pump();

    await _openNav(tester, 'dashboard');
    await _openNav(tester, 'tunnels');

    expect(find.text('Edit irc-out'), findsOneWidget);
    expect(_fieldText(tester, const Key('tunnel-field-port')), '7000');
    expect(
      controller.tunnels.firstWhere((t) => t.name == 'irc-out').port,
      '6668',
    );
    expect(find.byKey(const Key('tunnel-section-http')), findsOneWidget);
    expect(controller.tunnelDraft, isNotNull);
  });

  testWidgets('Tunnels discard after a tab switch clears the draft', (
    tester,
  ) async {
    final controller = await _pumpApp(tester);
    await _openNav(tester, 'tunnels');

    await tester.tap(find.byKey(const Key('tunnel-row-irc-out')));
    await tester.pump();
    await tester.enterText(find.byKey(const Key('tunnel-field-port')), '7000');
    await tester.pump();

    await _openNav(tester, 'dashboard');
    await _openNav(tester, 'tunnels');
    expect(_fieldText(tester, const Key('tunnel-field-port')), '7000');

    await tester.tap(find.byKey(const Key('tunnel-discard')));
    await tester.pump();
    expect(_fieldText(tester, const Key('tunnel-field-port')), '6668');
    expect(controller.tunnelDraft, isNull);

    await _openNav(tester, 'network');
    await _openNav(tester, 'tunnels');
    expect(find.text('Edit irc-out'), findsOneWidget);
    expect(_fieldText(tester, const Key('tunnel-field-port')), '6668');
  });

  testWidgets('Tunnels save after a tab switch clears the draft', (
    tester,
  ) async {
    final controller = await _pumpApp(tester);
    await _openNav(tester, 'tunnels');

    await tester.tap(find.byKey(const Key('tunnel-row-irc-out')));
    await tester.pump();
    await tester.enterText(find.byKey(const Key('tunnel-field-port')), '7001');
    await tester.pump();

    await _openNav(tester, 'dashboard');
    await _openNav(tester, 'tunnels');
    await tester.tap(find.byKey(const Key('tunnel-save')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(
      controller.tunnels.firstWhere((t) => t.name == 'irc-out').port,
      '7001',
    );
    expect(controller.tunnelDraft, isNull);

    await _openNav(tester, 'dashboard');
    await _openNav(tester, 'tunnels');
    await tester.tap(find.byKey(const Key('tunnel-row-irc-out')));
    await tester.pump();
    expect(_fieldText(tester, const Key('tunnel-field-port')), '7001');
  });

  testWidgets('new Tunnels draft survives a tab switch', (tester) async {
    final controller = await _pumpApp(tester);
    await _openNav(tester, 'tunnels');

    await tester.tap(find.byKey(const Key('add-tunnel')));
    await tester.pump();
    await tester.enterText(find.byKey(const Key('tunnel-field-name')), 'git');
    await tester.enterText(find.byKey(const Key('tunnel-field-port')), '9418');
    await tester.enterText(
      find.byKey(const Key('tunnel-field-dest')),
      'git.idk.i2p',
    );
    await tester.enterText(
      find.byKey(const Key('tunnel-field-keys')),
      'git-client.dat',
    );
    await tester.pump();

    await _openNav(tester, 'dashboard');
    await _openNav(tester, 'tunnels');

    expect(find.text('New tunnel'), findsOneWidget);
    expect(_fieldText(tester, const Key('tunnel-field-name')), 'git');
    expect(_fieldText(tester, const Key('tunnel-field-port')), '9418');
    expect(_fieldText(tester, const Key('tunnel-field-dest')), 'git.idk.i2p');
    expect(_fieldText(tester, const Key('tunnel-field-keys')), 'git-client.dat');
    expect(controller.tunnels.any((t) => t.name == 'git'), isFalse);
    expect(find.byKey(const Key('tunnel-section-http')), findsOneWidget);
    expect(find.text('HTTP SERVERS'), findsOneWidget);
  });

  testWidgets('prefilled Tunnels draft survives a tab switch', (tester) async {
    await _pumpApp(tester);
    await _openNav(tester, 'tunnels');

    final prefill = find.byKey(const Key('prefill-preset-ssh-client'));
    await tester.ensureVisible(prefill);
    await tester.tap(prefill);
    await tester.pump();
    expect(find.text('New tunnel'), findsOneWidget);
    expect(_fieldText(tester, const Key('tunnel-field-name')), 'ssh-client');

    await _openNav(tester, 'settings');
    await _openNav(tester, 'tunnels');

    expect(find.text('New tunnel'), findsOneWidget);
    expect(_fieldText(tester, const Key('tunnel-field-name')), 'ssh-client');
    expect(_fieldText(tester, const Key('tunnel-field-port')), '2222');
    expect(find.byKey(const Key('tunnel-section-http')), findsOneWidget);
  });

  testWidgets('discarding a new Tunnels draft clears it across tab switches', (
    tester,
  ) async {
    final controller = await _pumpApp(tester);
    await _openNav(tester, 'tunnels');

    await tester.tap(find.byKey(const Key('add-http-server')));
    await tester.pump();
    await tester.enterText(find.byKey(const Key('tunnel-field-name')), 'blog');
    await tester.pump();

    await _openNav(tester, 'dashboard');
    await _openNav(tester, 'tunnels');
    expect(find.text('New tunnel'), findsOneWidget);

    await tester.tap(find.byKey(const Key('tunnel-discard')));
    await tester.pump();
    expect(find.text('New tunnel'), findsNothing);
    expect(controller.tunnelDraft, isNull);

    await _openNav(tester, 'dashboard');
    await _openNav(tester, 'tunnels');
    expect(find.text('New tunnel'), findsNothing);
    expect(find.byKey(const Key('tunnel-section-http')), findsOneWidget);
  });
}
