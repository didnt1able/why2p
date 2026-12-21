import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:i2pd_desktop/app_controller.dart';
import 'package:i2pd_desktop/main.dart';
import 'package:i2pd_desktop/models.dart';

void main() {
  test('formats rates and uptime', () {
    expect(formatRate(2048), '2.0 KB/s');
    expect(formatUptime(65000), '1m 5s');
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
    expect(find.text('Tunnel activity'), findsOneWidget);
    expect(find.byKey(const Key('tf-5m')), findsOneWidget);
    await tester.tap(find.byIcon(Icons.lan_outlined));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Network & Interface'), findsOneWidget);
    expect(find.byKey(const Key('perf-stealth')), findsOneWidget);
    expect(find.byKey(const Key('nat-card')), findsOneWidget);
    expect(find.byKey(const Key('route-warning')), findsOneWidget);
    expect(find.byKey(const Key('recheck-route')), findsOneWidget);
    await tester.tap(find.byKey(const Key('recheck-route')));
    await tester.pump();
    expect(find.byKey(const Key('route-warning')), findsOneWidget);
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
    tester.view.physicalSize = const Size(1500, 1200);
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
    expect(find.text('irc-out  ·  client'), findsOneWidget);
    expect(find.text('website  ·  http'), findsOneWidget);
    final first = tester.getRect(find.text('irc-out  ·  client'));
    final second = tester.getRect(find.text('website  ·  http'));
    expect(second.top - first.bottom, greaterThan(24));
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

  testWidgets('command palette, directory, presets, backup, and settings', (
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

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Command palette'), findsOneWidget);
    await tester.enterText(
      find.byKey(const Key('palette-search')),
      'Directory',
    );
    await tester.pump();
    await tester.tap(find.byKey(const Key('palette-tab-4')));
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
    expect(find.text('SAM / qBittorrent helper'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.settings_outlined));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Backup & Restore'), findsOneWidget);
    await tester.tap(find.byKey(const Key('accent-indigo')));
    await tester.pump();
    expect(controller.accent, 'indigo');
    await tester.enterText(
      find.byKey(const Key('backup-passphrase')),
      'demo-pass',
    );
    await tester.tap(find.byKey(const Key('backup-export')));
    await tester.pump();
    expect(find.byKey(const Key('backup-status')), findsOneWidget);
    expect(find.text('Demo backup ready'), findsOneWidget);
  });
}
