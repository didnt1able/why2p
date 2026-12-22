import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:i2pd_desktop/app_controller.dart';
import 'package:i2pd_desktop/contrast.dart';
import 'package:i2pd_desktop/main.dart';
import 'package:i2pd_desktop/theme.dart';
import 'package:material_ui/material_ui.dart';

double _linearize(double channel) {
  return channel <= 0.04045
      ? channel / 12.92
      : math.pow((channel + 0.055) / 1.055, 2.4).toDouble();
}

double relativeLuminance(Color color) {
  return 0.2126 * _linearize(color.r) +
      0.7152 * _linearize(color.g) +
      0.0722 * _linearize(color.b);
}

Color composite(Color foreground, Color background) {
  return Color.alphaBlend(foreground, background);
}

double contrastRatio(Color a, Color b) {
  final l1 = relativeLuminance(a);
  final l2 = relativeLuminance(b);
  final lighter = math.max(l1, l2);
  final darker = math.min(l1, l2);
  return (lighter + 0.05) / (darker + 0.05);
}

Color? containerColor(WidgetTester tester, Finder finder) {
  final widget = tester.widget(finder);
  if (widget is Container) {
    final decoration = widget.decoration;
    if (decoration is BoxDecoration) return decoration.color;
    return widget.color;
  }
  return null;
}

Future<AppController> pumpDarkApp(
  WidgetTester tester, {
  String accent = 'teal',
}) async {
  tester.view.physicalSize = const Size(1500, 1100);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  final controller = AppController(demo: true);
  await controller.boot();
  controller.setAccent(accent);
  controller.setTheme(ThemeMode.dark);
  await tester.pumpWidget(I2pdDesktopApp(controller: controller));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
  return controller;
}

void main() {
  test('palette keeps light pastels and dark tinted fills', () {
    expect(ContrastPalette.establishedLight, const Color(0xFFD9F3E6));
    expect(ContrastPalette.buildingLight, const Color(0xFFFFF1CC));
    expect(ContrastPalette.warningLight, const Color(0xFFFFF4D6));
    expect(ContrastPalette.establishedDark, const Color(0xFF153328));
    expect(ContrastPalette.buildingDark, const Color(0xFF362A12));
    expect(
      contrastRatio(
        ContrastPalette.establishedDarkFg,
        ContrastPalette.establishedDark,
      ),
      greaterThanOrEqualTo(7),
    );
    expect(
      contrastRatio(
        ContrastPalette.buildingDarkFg,
        ContrastPalette.buildingDark,
      ),
      greaterThanOrEqualTo(7),
    );
    expect(
      contrastRatio(ContrastPalette.warningDarkFg, ContrastPalette.warningDark),
      greaterThanOrEqualTo(7),
    );
    expect(
      contrastRatio(
        ContrastPalette.searchHighlightFg,
        ContrastPalette.searchHighlight,
      ),
      greaterThanOrEqualTo(7),
    );
    for (final accent in AppTheme.accents.keys) {
      final dark = AppTheme.dark(accent);
      for (final level in ['error', 'warn', 'debug', 'info']) {
        final colors = ContrastPalette.logLevelFor(dark.colorScheme, level);
        final chipBg = composite(
          colors.bg,
          dark.colorScheme.surfaceContainerLow,
        );
        expect(contrastRatio(colors.fg, chipBg), greaterThanOrEqualTo(4.5));
      }
    }
  });

  test('dark hop tracks separate from the card surface', () {
    for (final accent in AppTheme.accents.keys) {
      final scheme = AppTheme.dark(accent).colorScheme;
      final track = ContrastPalette.hopTrack(scheme);
      expect(
        contrastRatio(track, scheme.surfaceContainerLow),
        greaterThanOrEqualTo(3),
      );
      expect(track, isNot(scheme.surfaceContainerHighest));
      final bar = composite(
        scheme.primary.withValues(alpha: 0.62),
        scheme.surfaceContainerLow,
      );
      expect(
        contrastRatio(bar, scheme.surfaceContainerLow),
        greaterThanOrEqualTo(3),
      );
    }
  });

  testWidgets('dashboard tunnel pools and proxy dots stay contrast-safe', (
    tester,
  ) async {
    await pumpDarkApp(tester);

    final established = tester.widget<Container>(
      find.byKey(const Key('pool-tile-established')),
    );
    final building = tester.widget<Container>(
      find.byKey(const Key('pool-tile-building')),
    );
    expect(
      (established.decoration as BoxDecoration).color,
      ContrastPalette.establishedDark,
    );
    expect(
      (building.decoration as BoxDecoration).color,
      ContrastPalette.buildingDark,
    );

    final establishedLabel = tester.widget<Text>(
      find.descendant(
        of: find.byKey(const Key('pool-tile-established')),
        matching: find.text('Established'),
      ),
    );
    final buildingLabel = tester.widget<Text>(
      find.descendant(
        of: find.byKey(const Key('pool-tile-building')),
        matching: find.text('Building'),
      ),
    );
    expect(
      contrastRatio(
        establishedLabel.style!.color!,
        ContrastPalette.establishedDark,
      ),
      greaterThanOrEqualTo(7),
    );
    expect(
      contrastRatio(buildingLabel.style!.color!, ContrastPalette.buildingDark),
      greaterThanOrEqualTo(7),
    );

    final proxyDot = tester.widget<Icon>(
      find.byKey(const Key('proxy-dot-HTTP')),
    );
    expect(proxyDot.color, ContrastPalette.okDotDark);
    final card = AppTheme.dark().colorScheme.surfaceContainerLow;
    expect(contrastRatio(proxyDot.color!, card), greaterThanOrEqualTo(3));

    final pillDot = tester.widget<Container>(
      find.byKey(const Key('status-pill-dot')).first,
    );
    expect(
      (pillDot.decoration as BoxDecoration).color,
      ContrastPalette.okDotDark,
    );

    final sidebarDot = tester.widget<Container>(
      find.byKey(const Key('sidebar-ready-dot')),
    );
    expect(
      (sidebarDot.decoration as BoxDecoration).color,
      ContrastPalette.okDotDark,
    );
  });

  testWidgets('logs warning rows, search highlights, and level chips pass AA', (
    tester,
  ) async {
    await pumpDarkApp(tester);
    tester.view.physicalSize = const Size(1800, 1100);
    await tester.pump();
    await tester.tap(find.byKey(const Key('nav-logs')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    final warnRow = tester.widget<Container>(
      find.byKey(const Key('log-warn-row')),
    );
    expect(warnRow.color, ContrastPalette.warningDark);
    final warnTime = tester.widget<Text>(
      find.descendant(
        of: find.byKey(const Key('log-warn-row')),
        matching: find.text('18:41:19'),
      ),
    );
    expect(
      contrastRatio(warnTime.style!.color!, ContrastPalette.warningDark),
      greaterThanOrEqualTo(7),
    );

    for (final level in ['error', 'warn', 'debug', 'info']) {
      final chips = find.byKey(Key('log-level-chip-$level'));
      if (chips.evaluate().isEmpty) continue;
      final chip = tester.widget<Container>(chips.first);
      final fg = tester
          .widget<Text>(
            find.descendant(of: chips.first, matching: find.byType(Text)),
          )
          .style!
          .color!;
      final bg = (chip.decoration as BoxDecoration).color!;
      final rowBg = switch (level) {
        'warn' => ContrastPalette.warningDark,
        'error' => composite(
          AppTheme.dark().colorScheme.errorContainer.withValues(alpha: 0.45),
          AppTheme.dark().colorScheme.surfaceContainerLow,
        ),
        _ => AppTheme.dark().colorScheme.surfaceContainerLow,
      };
      final painted = composite(bg, rowBg);
      expect(contrastRatio(fg, painted), greaterThanOrEqualTo(4.5));
    }

    await tester.enterText(find.byKey(const Key('logs-search')), 'Router');
    await tester.pump();
    final rich = tester.widgetList<RichText>(find.byType(RichText));
    var foundHighlight = false;
    for (final text in rich) {
      text.text.visitChildren((span) {
        if (span is TextSpan &&
            span.style?.backgroundColor == ContrastPalette.searchHighlight) {
          foundHighlight = true;
          expect(span.style?.color, ContrastPalette.searchHighlightFg);
          expect(
            contrastRatio(
              ContrastPalette.searchHighlightFg,
              ContrastPalette.searchHighlight,
            ),
            greaterThanOrEqualTo(7),
          );
        }
        return true;
      });
    }
    expect(foundHighlight, isTrue);
  });

  testWidgets(
    'unsaved banner, listening pill, and sidebar shield stay readable',
    (tester) async {
      await pumpDarkApp(tester, accent: 'amber');
      final shield = tester.widget<Icon>(
        find.byKey(const Key('sidebar-shield')),
      );
      expect(shield.color, AppTheme.dark('amber').colorScheme.onPrimary);
      expect(
        contrastRatio(
          shield.color!,
          AppTheme.dark('amber').colorScheme.primary,
        ),
        greaterThanOrEqualTo(3),
      );

      await tester.tap(find.byKey(const Key('nav-settings')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      final listening = tester.widget<Container>(
        find.byKey(const Key('service-status-httpproxy')),
      );
      expect(
        (listening.decoration as BoxDecoration).color,
        ContrastPalette.establishedDark,
      );
      final listeningText = tester.widget<Text>(
        find.descendant(
          of: find.byKey(const Key('service-status-httpproxy')),
          matching: find.text('Listening'),
        ),
      );
      expect(
        contrastRatio(
          listeningText.style!.color!,
          ContrastPalette.establishedDark,
        ),
        greaterThanOrEqualTo(7),
      );

      await tester.tap(find.byKey(const Key('accent-amber')));
      await tester.pump();
      final check = tester.widget<Icon>(
        find.byKey(const Key('accent-check-amber')),
      );
      expect(
        contrastRatio(check.color!, AppTheme.accents['amber']!),
        greaterThanOrEqualTo(3),
      );

      await tester.enterText(
        find.byKey(const Key('service-listen-httpproxy')),
        '5555',
      );
      await tester.pump();
      final banner = tester.widget<Container>(
        find.byKey(const Key('unsaved-changes-banner')),
      );
      expect(
        (banner.decoration as BoxDecoration).color,
        ContrastPalette.warningDark,
      );
      final bannerText = tester.widget<Text>(
        find.descendant(
          of: find.byKey(const Key('unsaved-changes-banner')),
          matching: find.textContaining('Unsaved changes'),
        ),
      );
      expect(
        contrastRatio(bannerText.style!.color!, ContrastPalette.warningDark),
        greaterThanOrEqualTo(7),
      );
      final icon = tester.widget<Icon>(
        find.byKey(const Key('unsaved-changes-icon')),
      );
      expect(
        contrastRatio(icon.color!, ContrastPalette.warningDark),
        greaterThanOrEqualTo(3),
      );
    },
  );

  testWidgets('light mode keeps the original pastel fills', (tester) async {
    tester.view.physicalSize = const Size(1500, 1100);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final controller = AppController(demo: true);
    await controller.boot();
    controller.setTheme(ThemeMode.light);
    await tester.pumpWidget(I2pdDesktopApp(controller: controller));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(
      containerColor(tester, find.byKey(const Key('pool-tile-established'))),
      ContrastPalette.establishedLight,
    );
    expect(
      containerColor(tester, find.byKey(const Key('pool-tile-building'))),
      ContrastPalette.buildingLight,
    );

    await tester.tap(find.byKey(const Key('nav-settings')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(
      containerColor(tester, find.byKey(const Key('service-status-httpproxy'))),
      ContrastPalette.establishedLight,
    );
  });
}
