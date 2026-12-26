import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:i2pd_desktop/api_client.dart';
import 'package:i2pd_desktop/app_controller.dart';

void main() {
  test('refreshStatus ignores overlapping polls', () async {
    var statusCalls = 0;
    var inFlight = 0;
    var maxInFlight = 0;
    final client = MockClient((request) async {
      inFlight += 1;
      if (inFlight > maxInFlight) maxInFlight = inFlight;
      await Future<void>.delayed(const Duration(milliseconds: 80));
      inFlight -= 1;
      final path = request.url.path;
      if (path == '/v1/status') {
        statusCalls += 1;
        return http.Response(
          jsonEncode({
            'process': {'state': 'running', 'pid': 1},
            'router': {'ready': true, 'netStatusText': 'OK'},
            'config': <String, dynamic>{},
            'controlOk': true,
            'history': <dynamic>[],
            'proxies': <String, dynamic>{},
            'reachability': {'label': 'OK'},
            'liveTunnels': {'tunnels': <dynamic>[]},
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      if (path == '/v1/metrics') {
        return http.Response(
          jsonEncode({'peerQuality': <String, dynamic>{}}),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      if (path == '/v1/metrics/peers') {
        return http.Response(
          jsonEncode({
            'available': true,
            'peers': <dynamic>[],
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      if (path == '/api/torrents') {
        return http.Response(
          jsonEncode({'torrents': <dynamic>[]}),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      if (path == '/api/torrents/clients') {
        return http.Response(
          jsonEncode({'clients': <dynamic>[]}),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      if (path == '/v1/network/natpmp') {
        return http.Response(
          jsonEncode({'enabled': false}),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      return http.Response('{}', 200, headers: {'content-type': 'application/json'});
    });

    final controller = AppController(demo: false);
    controller.api = ApiClient(
      baseUrl: 'http://127.0.0.1:9',
      token: 'secret',
      client: client,
    );

    await Future.wait([
      controller.refreshStatus(),
      controller.refreshStatus(),
      controller.refreshStatus(),
    ]);

    expect(statusCalls, 1);
    expect(maxInFlight, 1);
    controller.api?.close();
  });

  test('refreshStatus skips metrics peer quality off the metrics tab', () async {
    final paths = <String>[];
    final client = MockClient((request) async {
      paths.add(request.url.path);
      final path = request.url.path;
      if (path == '/v1/status') {
        return http.Response(
          jsonEncode({
            'process': {'state': 'running', 'pid': 1},
            'router': {'ready': true, 'netStatusText': 'OK'},
            'config': <String, dynamic>{},
            'controlOk': true,
            'history': <dynamic>[],
            'proxies': <String, dynamic>{},
            'reachability': {'label': 'OK'},
            'liveTunnels': {'tunnels': <dynamic>[]},
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      if (path == '/api/torrents') {
        return http.Response(
          jsonEncode({'torrents': <dynamic>[]}),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      if (path == '/api/torrents/clients') {
        return http.Response(
          jsonEncode({'clients': <dynamic>[]}),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      return http.Response('{}', 200, headers: {'content-type': 'application/json'});
    });

    final controller = AppController(demo: false);
    controller.api = ApiClient(
      baseUrl: 'http://127.0.0.1:9',
      token: 'secret',
      client: client,
    );
    controller.setVisiblePage('dashboard');
    await controller.refreshStatus();
    expect(paths, isNot(contains('/v1/metrics')));
    expect(paths, isNot(contains('/v1/metrics/peers')));
    expect(paths, isNot(contains('/v1/network/natpmp')));

    paths.clear();
    controller.setVisiblePage('metrics');
    await controller.refreshStatus();
    expect(paths, contains('/v1/metrics'));
    expect(paths, contains('/v1/metrics/peers'));
    controller.api?.close();
  });
}
