import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:i2pd_desktop/app_controller.dart';
import 'package:i2pd_desktop/main.dart';
import 'package:i2pd_desktop/models.dart';
import 'package:i2pd_desktop/theme.dart';
import 'package:material_ui/material_ui.dart';

double _linearize(double channel) {
  return channel <= 0.04045
      ? channel / 12.92
      : math.pow((channel + 0.055) / 1.055, 2.4).toDouble();
}

double _contrastRatio(Color a, Color b) {
  final l1 =
      0.2126 * _linearize(a.r) +
      0.7152 * _linearize(a.g) +
      0.0722 * _linearize(a.b);
  final l2 =
      0.2126 * _linearize(b.r) +
      0.7152 * _linearize(b.g) +
      0.0722 * _linearize(b.b);
  final lighter = math.max(l1, l2);
  final darker = math.min(l1, l2);
  return (lighter + 0.05) / (darker + 0.05);
}

Future<AppController> _openLogs(
  WidgetTester tester, {
  ThemeMode themeMode = ThemeMode.light,
  int extraLines = 0,
}) async {
  tester.view.physicalSize = const Size(1500, 1100);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  final controller = AppController(demo: true);
  await controller.boot();
  controller.setTheme(themeMode);
  if (extraLines > 0) {
    controller.logs = [
      ...controller.logs,
      for (var i = 0; i < extraLines; i++)
        LogLine(
          raw:
              '19:${(i ~/ 60).toString().padLeft(2, '0')}:${(i % 60).toString().padLeft(2, '0')}@router/info - filler line $i',
          level: 'info',
        ),
    ];
  }
  await tester.pumpWidget(I2pdDesktopApp(controller: controller));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
  await tester.tap(find.byKey(const Key('nav-logs')));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
  for (var i = 0; i < 6; i++) {
    await tester.pump();
  }
  return controller;
}

Finder _logScroller(WidgetTester tester) {
  final nodes = find
      .descendant(
        of: find.byKey(const Key('logs-list')),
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

ScrollPosition _logPosition(WidgetTester tester) {
  return tester.state<ScrollableState>(_logScroller(tester)).position;
}

void main() {
  testWidgets('logs page no longer shows the Log volume card', (tester) async {
    await _openLogs(tester);

    expect(find.text('Log volume'), findsNothing);
    expect(find.text('Recent warnings & errors'), findsOneWidget);
    expect(find.text('Log settings'), findsOneWidget);
    expect(find.byKey(const Key('logs-resume-live')), findsNothing);
  });

  testWidgets('scrolling up pauses live logs and shows Resume live logs', (
    tester,
  ) async {
    final controller = await _openLogs(tester, extraLines: 80);
    final position = _logPosition(tester);
    expect(position.maxScrollExtent, greaterThan(80));
    expect(position.pixels, closeTo(position.maxScrollExtent, 1));
    expect(find.textContaining('Following'), findsOneWidget);
    expect(find.byKey(const Key('logs-resume-live')), findsNothing);

    await tester.drag(_logScroller(tester), const Offset(0, 280));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(position.pixels, lessThan(position.maxScrollExtent - 32));
    expect(find.text('Paused'), findsOneWidget);
    expect(find.byKey(const Key('logs-resume-live')), findsOneWidget);
    expect(find.text('Resume live logs'), findsWidgets);
    expect(controller.logsLive, isFalse);

    final pausedOffset = position.pixels;
    controller.logs = [
      ...controller.logs,
      LogLine(
        raw: '20:00:00@router/info - line that arrived while paused',
        level: 'info',
      ),
    ];
    controller.notifyListeners();
    await tester.pump();
    await tester.pump();
    expect(_logPosition(tester).pixels, closeTo(pausedOffset, 1));
    expect(find.text('Paused'), findsOneWidget);
  });

  testWidgets('Resume live logs jumps to the bottom and follows again', (
    tester,
  ) async {
    await _openLogs(tester, extraLines: 80);
    await tester.drag(_logScroller(tester), const Offset(0, 280));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('logs-resume-live')), findsOneWidget);

    await tester.tap(find.byKey(const Key('logs-resume-live')));
    await tester.pump();
    for (var i = 0; i < 6; i++) {
      await tester.pump();
    }
    await tester.pump(const Duration(milliseconds: 300));

    final position = _logPosition(tester);
    expect(position.pixels, closeTo(position.maxScrollExtent, 1));
    expect(find.textContaining('Following'), findsOneWidget);
    expect(find.text('Paused'), findsNothing);
    expect(find.byKey(const Key('logs-resume-live')), findsNothing);
    expect(find.text('Resume live logs'), findsNothing);
    expect(find.text('Pause'), findsOneWidget);
  });

  testWidgets('Resume live logs button meets WCAG AA in light and dark mode', (
    tester,
  ) async {
    for (final mode in [ThemeMode.light, ThemeMode.dark]) {
      await _openLogs(tester, themeMode: mode, extraLines: 80);
      await tester.tap(find.byKey(const Key('logs-pause')));
      await tester.pump();

      final button = tester.widget<FilledButton>(
        find.byKey(const Key('logs-resume-live')),
      );
      final scheme = mode == ThemeMode.dark
          ? AppTheme.dark().colorScheme
          : AppTheme.light().colorScheme;
      final background =
          button.style?.backgroundColor?.resolve({}) ?? scheme.primary;
      final foreground =
          button.style?.foregroundColor?.resolve({}) ?? scheme.onPrimary;
      expect(_contrastRatio(foreground, background), greaterThanOrEqualTo(4.5));
      expect(find.text('Resume live logs'), findsWidgets);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 1));
    }
  });
}
