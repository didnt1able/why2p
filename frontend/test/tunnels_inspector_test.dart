import 'package:flutter_test/flutter_test.dart';
import 'package:i2pd_desktop/app_controller.dart';
import 'package:i2pd_desktop/main.dart';
import 'package:material_ui/material_ui.dart';

Future<void> _openTunnels(WidgetTester tester, AppController controller) async {
  tester.view.physicalSize = const Size(1500, 1400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(I2pdDesktopApp(controller: controller));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
  await tester.tap(find.byIcon(Icons.alt_route_outlined));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

void main() {
  testWidgets(
    'tunnels master-detail filters, selects, and keeps HTTP servers',
    (tester) async {
      final controller = AppController(demo: true);
      await controller.boot();
      await _openTunnels(tester, controller);

      expect(find.text('Tunnels'), findsWidgets);
      expect(
        find.text(
          'Select a tunnel on the left to inspect and edit here. Changes apply without a dialog.',
        ),
        findsOneWidget,
      );
      expect(find.byKey(const Key('tunnel-section-http')), findsOneWidget);
      expect(find.text('HTTP SERVERS'), findsOneWidget);
      expect(find.byKey(const Key('tunnel-row-irc-out')), findsOneWidget);
      expect(find.byKey(const Key('tunnel-row-website')), findsOneWidget);
      expect(find.byKey(const Key('tunnel-preset-irc')), findsOneWidget);
      expect(
        find.byKey(const Key('tunnel-preset-http-server')),
        findsOneWidget,
      );
      expect(find.text('SAM / qBittorrent helper'), findsOneWidget);
      expect(find.byKey(const Key('preset-state-sam')), findsOneWidget);
      expect(
        tester.widget<Text>(find.byKey(const Key('preset-state-sam'))).data,
        'Enabled',
      );

      await tester.tap(find.byKey(const Key('tunnel-row-website')));
      await tester.pump();
      expect(find.text('Edit website'), findsOneWidget);
      expect(find.byKey(const Key('tunnel-b32')), findsOneWidget);
      expect(
        find.text(
          'wwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwww.b32.i2p',
        ),
        findsWidgets,
      );

      await tester.tap(find.byKey(const Key('tunnel-row-irc-out')));
      await tester.pump();
      expect(find.text('Edit irc-out'), findsOneWidget);

      await tester.enterText(find.byKey(const Key('tunnel-filter')), 'website');
      await tester.pump();
      expect(find.byKey(const Key('tunnel-row-website')), findsOneWidget);
      expect(find.byKey(const Key('tunnel-row-irc-out')), findsNothing);

      await tester.enterText(find.byKey(const Key('tunnel-filter')), '');
      await tester.pump();
      await tester.tap(find.byKey(const Key('tunnel-filter-http')));
      await tester.pump();
      expect(find.byKey(const Key('tunnel-row-website')), findsOneWidget);
      expect(find.byKey(const Key('tunnel-row-irc-out')), findsNothing);
      expect(find.text('CLIENT TUNNELS'), findsNothing);
      expect(find.byKey(const Key('tunnel-section-http')), findsOneWidget);

      await tester.tap(find.byKey(const Key('tunnel-filter-client')));
      await tester.pump();
      expect(find.byKey(const Key('tunnel-row-irc-out')), findsOneWidget);
      expect(find.byKey(const Key('tunnel-row-website')), findsNothing);

      await tester.enterText(find.byKey(const Key('tunnel-filter')), 'no-such');
      await tester.pump();
      expect(find.text('No tunnels match this filter.'), findsOneWidget);
    },
  );

  testWidgets('inline editor discards and saves tunnel changes', (
    tester,
  ) async {
    final controller = AppController(demo: true);
    await controller.boot();
    await _openTunnels(tester, controller);

    await tester.tap(find.byKey(const Key('tunnel-row-irc-out')));
    await tester.pump();
    await tester.enterText(find.byKey(const Key('tunnel-field-port')), '7000');
    await tester.pump();
    await tester.tap(find.byKey(const Key('tunnel-discard')));
    await tester.pump();
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('tunnel-field-port')))
          .controller
          ?.text,
      '6668',
    );
    expect(
      controller.tunnels.firstWhere((t) => t.name == 'irc-out').port,
      '6668',
    );

    await tester.enterText(find.byKey(const Key('tunnel-field-port')), '7001');
    await tester.pump();
    await tester.tap(find.byKey(const Key('tunnel-save')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Saved irc-out'), findsOneWidget);
    expect(
      controller.tunnels.firstWhere((t) => t.name == 'irc-out').port,
      '7001',
    );
  });

  testWidgets('presets prefill and add tunnel opens an inline draft', (
    tester,
  ) async {
    final controller = AppController(demo: true);
    await controller.boot();
    await _openTunnels(tester, controller);

    final prefill = find.byKey(const Key('prefill-preset-ssh-client'));
    await tester.ensureVisible(prefill);
    await tester.tap(prefill);
    await tester.pump();
    expect(find.text('New tunnel'), findsOneWidget);
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('tunnel-field-name')))
          .controller
          ?.text,
      'ssh-client',
    );
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('tunnel-field-port')))
          .controller
          ?.text,
      '2222',
    );

    await tester.tap(find.byKey(const Key('tunnel-discard')));
    await tester.pump();

    await tester.tap(find.byKey(const Key('add-http-server')));
    await tester.pump();
    expect(find.text('New tunnel'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('tunnel-field-type')),
        matching: find.text('http'),
      ),
      findsOneWidget,
    );

    await tester.enterText(find.byKey(const Key('tunnel-field-name')), 'blog');
    await tester.enterText(find.byKey(const Key('tunnel-field-port')), '8088');
    await tester.pump();
    await tester.tap(find.byKey(const Key('tunnel-save')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Saved blog'), findsOneWidget);
    expect(controller.tunnels.any((t) => t.name == 'blog'), isTrue);
    expect(find.byKey(const Key('tunnel-row-blog')), findsOneWidget);
    expect(find.byKey(const Key('tunnel-section-http')), findsOneWidget);

    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('add-tunnel')));
    await tester.pump();
    expect(find.text('New tunnel'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('tunnel-field-name')), 'git');
    await tester.enterText(find.byKey(const Key('tunnel-field-port')), '9418');
    await tester.enterText(
      find.byKey(const Key('tunnel-field-dest')),
      'git.idk.i2p',
    );
    await tester.tap(find.byKey(const Key('tunnel-save')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(controller.tunnels.any((t) => t.name == 'git'), isTrue);
    expect(find.byKey(const Key('tunnel-row-git')), findsOneWidget);
  });
}
