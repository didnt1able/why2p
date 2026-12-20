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
      'config': {'ifname': 'wg0', 'httpproxy': {'enabled': true, 'port': 4444}},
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
    await tester.tap(find.byIcon(Icons.lan_outlined));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Network & Interface'), findsOneWidget);
  });
}
