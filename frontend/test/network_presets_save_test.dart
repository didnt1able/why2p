import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:i2pd_desktop/app_controller.dart';
import 'package:i2pd_desktop/backend_launcher.dart';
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
    tester
        .widget<TextField>(find.byKey(const Key('share-field')))
        .controller!
        .text,
    share,
  );
  expect(
    tester
        .widget<SwitchListTile>(find.byKey(const Key('notransit-switch')))
        .value,
    notransit,
  );
  expect(
    tester
        .widget<SwitchListTile>(find.byKey(const Key('floodfill-switch')))
        .value,
    floodfill,
  );
}

void main() {
  test('fake backend controller applies a preset over HTTP', () async {
    HttpOverrides.global = null;
    final fake = await _FakeBackend.start();
    final controller = AppController(demo: false, launcher: fake.launcher);
    await controller.boot();
    expect(controller.error, isNull, reason: 'boot error: ${controller.error}');
    final msg = await controller.applyPerfPreset('fast');
    expect(msg, contains('Applied'));
    expect(controller.status.config.bandwidth, 'X');
    await controller.shutdown();
    await fake.close();
  });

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
    testWidgets(
      'performance preset ${preset.id} applies and survives refresh',
      (tester) async {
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
      },
    );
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

  testWidgets(
    'fake API preset applies immediately and survives a delayed refresh',
    (tester) async {
      final fake = await tester.runAsync(_FakeBackend.start);
      addTearDown(fake!.close);
      final controller = await _openFakeNetwork(tester, fake);

      fake.presetDelay = const Duration(milliseconds: 250);
      await tester.ensureVisible(find.byKey(const Key('perf-fast')));
      await tester.tap(find.byKey(const Key('perf-fast')));
      await _waitUntil(tester, () => controller.status.config.bandwidth == 'X');
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 500)),
      );
      await tester.pump();
      expect(controller.status.config.bandwidth, 'X');
      expect(find.text('Applied Fast'), findsOneWidget);
      expect(find.byKey(const Key('perf-active-fast')), findsOneWidget);
      await _reveal(tester, const Key('bandwidth-field'));
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('bandwidth-field')))
            .controller!
            .text,
        'X',
      );
      expect(find.byKey(const Key('unsaved-changes-banner')), findsNothing);

      await tester.runAsync(controller.refreshStatus);
      await tester.pump();
      expect(controller.status.config.bandwidth, 'X');
      expect(controller.status.config.share, 100);
      await _reveal(tester, const Key('bandwidth-field'));
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('bandwidth-field')))
            .controller!
            .text,
        'X',
      );
      expect(
        find.byKey(const Key('perf-active-fast'), skipOffstage: false),
        findsOneWidget,
      );

      await _closeFake(tester, controller, fake);
    },
  );

  testWidgets(
    'fake API save clears the banner after a delayed PUT and refresh',
    (tester) async {
      final fake = await tester.runAsync(_FakeBackend.start);
      addTearDown(fake!.close);
      final controller = await _openFakeNetwork(tester, fake);

      await _reveal(tester, const Key('router-host'));
      await tester.enterText(
        find.byKey(const Key('router-host')),
        '203.0.113.44',
      );
      await tester.pump();
      expect(find.byKey(const Key('unsaved-changes-banner')), findsOneWidget);

      fake.saveDelay = const Duration(milliseconds: 250);
      await tester.tap(find.byKey(const Key('unsaved-save')));
      await _waitUntil(
        tester,
        () =>
            controller.status.config.host == '203.0.113.44' &&
            find.byKey(const Key('unsaved-changes-banner')).evaluate().isEmpty,
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 500)),
      );
      await tester.pump();
      expect(find.byKey(const Key('unsaved-changes-banner')), findsNothing);

      await tester.runAsync(controller.refreshStatus);
      await tester.pump();
      expect(controller.status.config.host, '203.0.113.44');
      expect(find.byKey(const Key('unsaved-changes-banner')), findsNothing);
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('router-host')))
            .controller!
            .text,
        '203.0.113.44',
      );

      await _closeFake(tester, controller, fake);
    },
  );

  testWidgets('fake API failed save keeps the banner and shows the error', (
    tester,
  ) async {
    final fake = await tester.runAsync(_FakeBackend.start);
    addTearDown(fake!.close);
    final controller = await _openFakeNetwork(tester, fake);

    await _reveal(tester, const Key('router-host'));
    await tester.enterText(
      find.byKey(const Key('router-host')),
      '203.0.113.77',
    );
    await tester.pump();
    expect(find.byKey(const Key('unsaved-changes-banner')), findsOneWidget);

    fake.failSave = true;
    await tester.tap(find.byKey(const Key('unsaved-save')));
    await _waitUntil(
      tester,
      () => find
          .textContaining('Could not save network settings')
          .evaluate()
          .isNotEmpty,
    );
    expect(find.byKey(const Key('unsaved-changes-banner')), findsOneWidget);
    expect(controller.status.config.host, isNot('203.0.113.77'));
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('router-host')))
          .controller!
          .text,
      '203.0.113.77',
    );

    await _closeFake(tester, controller, fake);
  });

  testWidgets('NAT-PMP gateway draft survives status polls', (tester) async {
    final fake = await tester.runAsync(_FakeBackend.start);
    addTearDown(fake!.close);
    final controller = await _openFakeNetwork(tester, fake);

    await _reveal(tester, const Key('natpmp-gateway'));
    await tester.enterText(find.byKey(const Key('natpmp-gateway')), '10.2.0.9');
    await tester.pump();
    await tester.runAsync(controller.refreshStatus);
    await tester.pump();
    controller.notifyListeners();
    await tester.pump();
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('natpmp-gateway')))
          .controller!
          .text,
      '10.2.0.9',
    );

    await _closeFake(tester, controller, fake);
  });

  testWidgets('backend-only host change syncs an untouched Network form', (
    tester,
  ) async {
    final fake = await tester.runAsync(_FakeBackend.start);
    addTearDown(fake!.close);
    final controller = await _openFakeNetwork(tester, fake);

    fake.config['host'] = '198.51.100.20';
    fake.config['port'] = '18888';
    await tester.runAsync(controller.refreshStatus);
    await tester.pump();
    expect(find.byKey(const Key('unsaved-changes-banner')), findsNothing);
    await _reveal(tester, const Key('router-host'));
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('router-host')))
          .controller!
          .text,
      '198.51.100.20',
    );

    await _closeFake(tester, controller, fake);
  });
}

Future<AppController> _openFakeNetwork(
  WidgetTester tester,
  _FakeBackend fake,
) async {
  HttpOverrides.global = null;
  tester.view.physicalSize = const Size(1500, 2400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  final controller = AppController(demo: false, launcher: fake.launcher);
  await tester.runAsync(controller.boot);
  expect(controller.error, isNull, reason: 'boot error: ${controller.error}');
  await tester.pumpWidget(I2pdDesktopApp(controller: controller));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
  await tester.tap(find.byKey(const Key('nav-network')));
  await tester.pump();
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 200)),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
  return controller;
}

Future<void> _waitUntil(WidgetTester tester, bool Function() done) async {
  for (var i = 0; i < 50; i++) {
    if (done()) return;
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pump(const Duration(milliseconds: 50));
  }
  fail('timed out waiting for fake API update');
}

Future<void> _closeFake(
  WidgetTester tester,
  AppController controller, [
  _FakeBackend? fake,
]) async {
  if (fake != null) {
    fake.presetDelay = Duration.zero;
    fake.saveDelay = Duration.zero;
  }
  await tester.runAsync(controller.refreshStatus);
  await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
  await tester.pump();
  await tester.runAsync(controller.shutdown);
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 200)),
  );
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(seconds: 1));
}

class _FakeLauncher extends BackendLauncher {
  _FakeLauncher(this.baseUrl);
  final String baseUrl;

  @override
  Future<BackendHandle> start() async {
    final proc = await Process.start('sleep', ['120']);
    return BackendHandle(baseUrl: baseUrl, token: 'test-token', process: proc);
  }

  @override
  Future<void> stop() async {}
}

class _FakeBackend {
  _FakeBackend._(this._server, this.launcher);

  final HttpServer _server;
  final _FakeLauncher launcher;
  Duration presetDelay = Duration.zero;
  Duration saveDelay = Duration.zero;
  bool failSave = false;
  final Map<String, dynamic> config = {
    'ifname': '',
    'ifname4': '',
    'ifname6': '',
    'address4': '',
    'address6': '',
    'port': '',
    'host': '',
    'ipv4': true,
    'ipv6': false,
    'nat': true,
    'notransit': false,
    'floodfill': false,
    'bandwidth': 'L',
    'share': 100,
    'upnp': true,
    'loglevel': 'info',
    'httpproxy': {'enabled': true, 'address': '127.0.0.1', 'port': 4444},
    'socksproxy': {'enabled': true, 'address': '127.0.0.1', 'port': 4447},
    'sam': {'enabled': true, 'address': '127.0.0.1', 'port': 7656},
    'i2cp': {'enabled': false, 'address': '127.0.0.1', 'port': 7654},
    'bob': {'enabled': false, 'address': '127.0.0.1', 'port': 2827},
    'i2pcontrol': {'enabled': true, 'address': '127.0.0.1', 'port': 7650},
    'webconsole': {'enabled': true, 'address': '127.0.0.1', 'port': 7070},
    'httpOutproxy': '',
    'socksOutproxy': '',
    'socksOutproxyEnabled': false,
    'reseedUrls': '',
    'reseedVerify': true,
    'addressbookEnabled': true,
    'addressbookDefaultUrl': '',
    'addressbookSubscriptions': '',
  };

  static Future<_FakeBackend> start() async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    late final _FakeBackend fake;
    fake = _FakeBackend._(
      server,
      _FakeLauncher('http://127.0.0.1:${server.port}'),
    );
    server.listen(fake._handle);
    return fake;
  }

  Future<void> close() async {
    await _server.close(force: true);
  }

  Future<void> _handle(HttpRequest request) async {
    final path = request.uri.path;
    try {
      if (request.method == 'GET' && path == '/v1/status') {
        await _json(request, {
          'process': {'state': 'running', 'pid': 42, 'version': 'fake'},
          'router': {'ready': true, 'netStatusText': 'OK'},
          'config': config,
          'controlOk': true,
          'history': [],
          'proxies': {},
          'reachability': {'label': 'OK'},
          'liveTunnels': {'tunnels': []},
        });
        return;
      }
      if (request.method == 'PUT' && path == '/v1/config') {
        if (saveDelay > Duration.zero) {
          await Future<void>.delayed(saveDelay);
        }
        if (failSave) {
          request.response.statusCode = 500;
          await _json(request, {'error': 'save failed'});
          return;
        }
        final body = jsonDecode(await utf8.decodeStream(request)) as Map;
        config
          ..clear()
          ..addAll(Map<String, dynamic>.from(body));
        await _json(request, config);
        return;
      }
      if (request.method == 'POST' && path == '/v1/presets/performance') {
        if (presetDelay > Duration.zero) {
          await Future<void>.delayed(presetDelay);
        }
        final body = jsonDecode(await utf8.decodeStream(request)) as Map;
        final id = '${body['id']}';
        final preset = _presets.firstWhere((item) => item['id'] == id);
        config['bandwidth'] = preset['bandwidth'];
        config['share'] = preset['share'];
        config['notransit'] = preset['notransit'];
        config['floodfill'] = preset['floodfill'];
        await _json(request, {
          'config': config,
          'preset': preset,
          'message': 'Applied ${preset['name']}',
        });
        return;
      }
      final fallback = _fallback(path);
      final delayMs = fallback.remove('_delayMs');
      if (delayMs is int && delayMs > 0) {
        await Future<void>.delayed(Duration(milliseconds: delayMs));
      }
      await _json(request, fallback);
    } catch (e) {
      request.response.statusCode = 500;
      await _json(request, {'error': '$e'});
    }
  }

  Map<String, dynamic> _fallback(String path) {
    switch (path) {
      case '/v1/metrics':
        return {};
      case '/v1/metrics/peers':
        return {'available': false, 'peers': []};
      case '/v1/interfaces':
        return {'interfaces': []};
      case '/v1/tunnels':
        return {'tunnels': []};
      case '/v1/addressbook':
        return {'entries': []};
      case '/v1/browsers':
        return {'browsers': [], 'custom': []};
      case '/v1/logs':
        return {'lines': []};
      case '/v1/eepsites':
        return {'sites': []};
      case '/v1/keys':
        return {'keys': []};
      case '/v1/directory':
        return {'sites': []};
      case '/v1/presets/tunnels':
        return {'presets': []};
      case '/v1/presets/performance':
        return {'presets': _presets};
      case '/v1/desktop/settings':
        return {
          'settings': {
            'natpmp': false,
            'natpmpGateway': '10.2.0.1',
            'themeMode': 'dark',
          },
          'trayAvailable': false,
        };
      case '/v1/desktop/events':
        return {'actions': [], 'trayAvailable': false, '_delayMs': 250};
      case '/v1/update/status':
      case '/v1/update/check':
        return {'state': 'idle', 'currentVersion': 'test'};
      case '/v1/network/diagnostics':
        return {
          'route': {'isDefaultRoute': true, 'routeLine': 'dev default'},
          'netStatus': 'OK',
          'port': '',
          'upnp': true,
          'reachability': {'label': 'OK'},
        };
      case '/v1/network/natpmp':
        return {'enabled': false, 'gateway': '10.2.0.1'};
      case '/api/torrents':
        return {'torrents': [], 'clients': []};
      case '/api/torrents/clients':
        return {'clients': []};
      default:
        return {'ok': true};
    }
  }

  Future<void> _json(HttpRequest request, Map<String, dynamic> body) async {
    request.response.headers.contentType = ContentType.json;
    request.response.write(jsonEncode(body));
    await request.response.close();
  }
}

const _presets = [
  {
    'id': 'stealth',
    'name': 'Stealth',
    'bandwidth': '256',
    'share': 40,
    'notransit': true,
    'floodfill': false,
    'summary': 'No transit, modest bandwidth, 3-hop tunnels.',
  },
  {
    'id': 'balanced',
    'name': 'Balanced',
    'bandwidth': 'L',
    'share': 100,
    'notransit': false,
    'floodfill': false,
    'summary': 'Default desktop balance.',
  },
  {
    'id': 'fast',
    'name': 'Fast',
    'bandwidth': 'X',
    'share': 100,
    'notransit': false,
    'floodfill': false,
    'summary': 'Higher bandwidth and tunnel counts.',
  },
  {
    'id': 'floodfill',
    'name': 'High-Share / Floodfill',
    'bandwidth': 'X',
    'share': 100,
    'notransit': false,
    'floodfill': true,
    'summary': 'Share more capacity.',
  },
];
