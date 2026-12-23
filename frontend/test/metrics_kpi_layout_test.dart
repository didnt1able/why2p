import 'package:flutter_test/flutter_test.dart';
import 'package:i2pd_desktop/app_controller.dart';
import 'package:i2pd_desktop/main.dart';
import 'package:i2pd_desktop/metrics_page.dart';
import 'package:i2pd_desktop/models.dart';
import 'package:i2pd_desktop/theme.dart';
import 'package:material_ui/material_ui.dart';

const _kpiKeys = [
  Key('metric-downloaded'),
  Key('metric-uploaded'),
  Key('metric-bandwidth'),
  Key('metric-peers'),
];

Future<AppController> _bootController({
  ThemeMode themeMode = ThemeMode.dark,
  MetricsSnapshot? metrics,
}) async {
  final controller = AppController(demo: true);
  await controller.boot();
  controller.setTheme(themeMode);
  if (metrics != null) {
    controller.metrics = metrics;
  }
  return controller;
}

Future<void> _pumpMetricsPage(
  WidgetTester tester, {
  required Size size,
  ThemeMode themeMode = ThemeMode.dark,
  MetricsSnapshot? metrics,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  final controller = await _bootController(
    themeMode: themeMode,
    metrics: metrics,
  );
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: themeMode,
      home: Scaffold(body: MetricsPage(controller: controller)),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

Future<void> _pumpAppMetrics(
  WidgetTester tester, {
  required Size size,
  ThemeMode themeMode = ThemeMode.dark,
  MetricsSnapshot? metrics,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  final controller = await _bootController(
    themeMode: themeMode,
    metrics: metrics,
  );
  await tester.pumpWidget(I2pdDesktopApp(controller: controller));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
  while (tester.takeException() != null) {}
  await tester.tap(find.byKey(const Key('nav-metrics')));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

List<Rect> _kpiRects(WidgetTester tester) {
  return [for (final key in _kpiKeys) tester.getRect(find.byKey(key))];
}

void _expectUniformCards(List<Rect> rects) {
  expect(rects, hasLength(4));
  for (final rect in rects.skip(1)) {
    expect(rect.width, closeTo(rects.first.width, 0.5));
    expect(rect.height, closeTo(rects.first.height, 0.5));
  }
}

void _expectSameRow(List<Rect> rects) {
  for (final rect in rects.skip(1)) {
    expect(rect.top, closeTo(rects.first.top, 0.5));
  }
  for (var i = 1; i < rects.length; i++) {
    expect(rects[i].left, greaterThan(rects[i - 1].right));
  }
}

MetricsSnapshot _filledMetrics() {
  return MetricsSnapshot(
    downloadedBytes: 18 * 1024 * 1024 * 1024 + 400 * 1024 * 1024,
    downloadedAvailable: true,
    uploadedBytes: 4 * 1024 * 1024 * 1024 + 200 * 1024 * 1024,
    uploadedAvailable: true,
    bandwidthBytes: 22 * 1024 * 1024 * 1024 + 600 * 1024 * 1024,
    bandwidthAvailable: true,
    lifetimePeers: 1284,
    lifetimePeersAvailable: true,
  );
}

void _expectSinglePeerQualityCard() {
  expect(find.text('Peer pool quality'), findsNothing);
  expect(find.byKey(const Key('metric-peer-quality')), findsNothing);
  expect(find.text('Peer Quality'), findsOneWidget);
  expect(find.byKey(const Key('peer-quality-card')), findsOneWidget);
}

void main() {
  test('metrics KPI columns stay wide, then step down', () {
    expect(metricsKpiColumns(1000), 4);
    expect(metricsKpiColumns(960), 4);
    expect(metricsKpiColumns(800), 4);
    expect(metricsKpiColumns(622), 4);
    expect(metricsKpiColumns(620), 2);
    expect(metricsKpiColumns(560), 2);
    expect(metricsKpiColumns(400), 2);
    expect(metricsKpiColumns(280), 1);
  });

  testWidgets(
    'metrics KPI cards stay in one horizontal row at medium desktop widths',
    (tester) async {
      for (final size in const [
        Size(1008, 900),
        Size(1048, 900),
        Size(1100, 900),
        Size(1200, 900),
      ]) {
        await _pumpMetricsPage(tester, size: size, metrics: _filledMetrics());
        _expectSinglePeerQualityCard();
        final rects = _kpiRects(tester);
        _expectUniformCards(rects);
        _expectSameRow(rects);
        expect(tester.takeException(), isNull);
      }
    },
  );

  testWidgets(
    'metrics KPI cards use a multi-column layout at narrower desktop widths',
    (tester) async {
      for (final size in const [Size(850, 900), Size(700, 900)]) {
        await _pumpAppMetrics(
          tester,
          size: size,
          themeMode: ThemeMode.light,
          metrics: _filledMetrics(),
        );
        _expectSinglePeerQualityCard();
        final rects = _kpiRects(tester);
        _expectUniformCards(rects);
        expect(rects[1].top, closeTo(rects[0].top, 0.5));
        expect(rects[1].left, greaterThan(rects[0].right));
        expect(tester.takeException(), isNull);
      }
    },
  );

  testWidgets(
    'metrics KPI cards stay readable in dark and light mode without overflow',
    (tester) async {
      for (final themeMode in [ThemeMode.dark, ThemeMode.light]) {
        for (final size in const [
          Size(1280, 900),
          Size(1000, 900),
          Size(850, 900),
          Size(680, 900),
        ]) {
          await _pumpMetricsPage(
            tester,
            size: size,
            themeMode: themeMode,
            metrics: _filledMetrics(),
          );
          expect(find.text('Downloaded'), findsOneWidget);
          expect(find.text('Uploaded'), findsOneWidget);
          expect(find.text('Bandwidth'), findsOneWidget);
          expect(find.text('Lifetime peers'), findsOneWidget);
          expect(find.text('18.4 GB'), findsOneWidget);
          expect(find.text('1,284'), findsOneWidget);
          _expectUniformCards(_kpiRects(tester));
          expect(tester.takeException(), isNull);
        }
      }
    },
  );

  testWidgets(
    'metrics KPI cards fall back to one column only when very narrow',
    (tester) async {
      await _pumpMetricsPage(
        tester,
        size: const Size(320, 900),
        metrics: _filledMetrics(),
      );
      final rects = _kpiRects(tester);
      _expectUniformCards(rects);
      expect(rects[1].top, greaterThan(rects[0].bottom));
      while (tester.takeException() != null) {}
    },
  );
}
