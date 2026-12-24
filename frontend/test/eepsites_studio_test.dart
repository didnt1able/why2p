import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:i2pd_desktop/app_controller.dart';
import 'package:i2pd_desktop/main.dart';
import 'package:material_ui/material_ui.dart';

Future<void> _openEepsites(WidgetTester tester, Size size) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final controller = AppController(demo: true);
  await controller.boot();
  await tester.pumpWidget(I2pdDesktopApp(controller: controller));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
  await tester.tap(find.byKey(const Key('nav-eepsites')));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

void main() {
  testWidgets('site studio master-detail selection, search, and filters', (
    tester,
  ) async {
    await _openEepsites(tester, const Size(1500, 1100));
    expect(find.byKey(const Key('eepsite-search')), findsOneWidget);
    expect(find.byKey(const Key('filter-all')), findsOneWidget);
    expect(find.byKey(const Key('site-row-field-notes')), findsOneWidget);
    expect(find.text('Field Notes'), findsWidgets);

    await tester.tap(find.byKey(const Key('site-row-why2p-docs')));
    await tester.pump();
    expect(find.text('why2p Docs'), findsWidgets);

    await tester.enterText(find.byKey(const Key('eepsite-search')), 'chibi');
    await tester.pump();
    expect(find.byKey(const Key('site-row-chibisafe')), findsOneWidget);
    expect(find.byKey(const Key('site-row-field-notes')), findsNothing);

    await tester.enterText(find.byKey(const Key('eepsite-search')), '');
    await tester.pump();
    await tester.tap(find.byKey(const Key('filter-proxy')));
    await tester.pump();
    expect(find.byKey(const Key('site-row-chibisafe')), findsOneWidget);
    expect(find.byKey(const Key('site-row-stats-dashboard')), findsOneWidget);
    expect(find.byKey(const Key('site-row-iso-mirror')), findsNothing);

    await tester.tap(find.byKey(const Key('filter-static')));
    await tester.pump();
    expect(find.byKey(const Key('site-row-iso-mirror')), findsOneWidget);
    expect(find.byKey(const Key('site-row-chibisafe')), findsNothing);
  });

  testWidgets('inspector exposes remaining tabs without Files or Deploy', (
    tester,
  ) async {
    await _openEepsites(tester, const Size(1500, 1100));
    expect(find.byKey(const Key('inspector-tab-overview')), findsOneWidget);
    expect(find.byKey(const Key('inspector-tab-logs')), findsOneWidget);
    expect(find.byKey(const Key('inspector-tab-domain')), findsOneWidget);
    expect(find.byKey(const Key('inspector-tab-settings')), findsOneWidget);
    expect(find.byKey(const Key('inspector-tab-files')), findsNothing);
    expect(find.text('Files'), findsNothing);
    expect(find.text('Files & Deploy'), findsNothing);
    expect(find.text('Deploy'), findsNothing);
    expect(find.textContaining('Tunnel health'), findsWidgets);
    expect(find.byKey(const Key('eepsite-status-strip')), findsOneWidget);
    expect(find.byKey(const Key('eepsite-editor')), findsNothing);
    expect(find.byKey(const Key('studio-tree')), findsNothing);
    expect(find.byKey(const Key('save-eepsite-file')), findsNothing);

    await tester.ensureVisible(find.text('Change hops...'));
    await tester.tap(find.text('Change hops...'));
    await tester.pump();
    expect(find.byKey(const Key('setting-inbound-length')), findsOneWidget);

    await tester.tap(find.byKey(const Key('inspector-tab-overview')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('inspector-tab-logs')));
    await tester.pump();
    expect(find.text('Access log'), findsWidgets);
    expect(find.text('Pause'), findsOneWidget);

    await tester.tap(find.byKey(const Key('inspector-tab-domain')));
    await tester.pump();
    expect(find.text('Vanity .i2p name'), findsOneWidget);
    expect(find.text('Export / backup .dat'), findsOneWidget);

    await tester.tap(find.byKey(const Key('inspector-tab-settings')));
    await tester.pump();
    expect(find.byKey(const Key('setting-directory-listing')), findsOneWidget);
    expect(find.byKey(const Key('setting-read-only')), findsOneWidget);
    expect(
      find.byKey(const Key('save-eepsite-settings'), skipOffstage: false),
      findsOneWidget,
    );
  });

  testWidgets('compact inspector exposes Open folder for static sites', (
    tester,
  ) async {
    await _openEepsites(tester, const Size(1280, 900));
    tester.view.physicalSize = const Size(1280, 560);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('inspector-tab-files')), findsNothing);
    expect(find.byKey(const Key('site-more-field-notes')), findsNothing);
    expect(find.byKey(const Key('open-folder-field-notes')), findsOneWidget);
    expect(find.byTooltip('Open folder'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.byKey(const Key('filter-proxy')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byKey(const Key('site-row-chibisafe')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('open-folder-chibisafe')), findsNothing);
    expect(find.byTooltip('Open folder'), findsNothing);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('site studio has no RenderFlex overflow at common widths', (
    tester,
  ) async {
    for (final size in [
      const Size(980, 900),
      const Size(1280, 900),
      const Size(1600, 1000),
    ]) {
      await _openEepsites(tester, size);
      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('inspector-tab-files')), findsNothing);
      await tester.tap(find.byKey(const Key('inspector-tab-logs')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(tester.takeException(), isNull);
      await tester.tap(find.byKey(const Key('inspector-tab-domain')));
      await tester.pump();
      expect(tester.takeException(), isNull);
      await tester.tap(find.byKey(const Key('inspector-tab-settings')));
      await tester.pump();
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('eepsite b32 copy uses the full 52-character address', (
    tester,
  ) async {
    await _openEepsites(tester, const Size(1500, 1100));
    const fullB32 =
        'op1r13hg4m35rgarzfh5jbeoetj2sqy3ahvpk3scfaz6ghqkpcxa.b32.i2p';
    expect(fullB32.length, 60);
    expect(fullB32.substring(0, fullB32.length - '.b32.i2p'.length).length, 52);

    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String?;
          return null;
        }
        if (call.method == 'Clipboard.getData') {
          return <String, dynamic>{'text': copied};
        }
        return null;
      },
    );
    addTearDown(() {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      );
    });

    expect(find.byKey(const Key('copy-eepsite-b32')), findsOneWidget);
    await tester.tap(find.byKey(const Key('copy-eepsite-b32')));
    await tester.pump();
    expect(copied, fullB32);
    expect(copied!.contains('…'), isFalse);
    expect(copied!.endsWith('.b32.i2p'), isTrue);

    await tester.tap(find.byKey(const Key('inspector-tab-domain')));
    await tester.pump();
    copied = null;
    await tester.tap(find.byKey(const Key('copy-eepsite-domain-b32')));
    await tester.pump();
    expect(copied, fullB32);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('eepsite settings edits survive live refresh ticks', (
    tester,
  ) async {
    await _openEepsites(tester, const Size(1500, 1100));
    await tester.tap(find.byKey(const Key('inspector-tab-settings')));
    await tester.pump();

    await tester.ensureVisible(find.byKey(const Key('setting-custom-404')));
    await tester.enterText(
      find.byKey(const Key('setting-custom-404')),
      'draft-404.html',
    );
    await tester.enterText(find.byKey(const Key('setting-rate-limit')), '77');
    await tester.enterText(
      find.byKey(const Key('setting-vanity-host')),
      'draft.i2p',
    );
    await tester.enterText(
      find.byKey(const Key('setting-inbound-length')),
      '4',
    );
    await tester.pump();

    await tester.pump(const Duration(seconds: 2));
    await tester.pump(const Duration(milliseconds: 300));

    expect(
      tester
          .widget<TextField>(find.byKey(const Key('setting-custom-404')))
          .controller!
          .text,
      'draft-404.html',
    );
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('setting-rate-limit')))
          .controller!
          .text,
      '77',
    );
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('setting-vanity-host')))
          .controller!
          .text,
      'draft.i2p',
    );
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('setting-inbound-length')))
          .controller!
          .text,
      '4',
    );

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('stale settings save does not overwrite a newer site draft', (
    tester,
  ) async {
    await _openEepsites(tester, const Size(1500, 1100));
    await tester.tap(find.byKey(const Key('inspector-tab-settings')));
    await tester.pump();

    await tester.ensureVisible(find.byKey(const Key('setting-custom-404')));
    await tester.enterText(
      find.byKey(const Key('setting-custom-404')),
      'saved-404.html',
    );
    await tester.pump();
    await tester.ensureVisible(find.byKey(const Key('save-eepsite-settings')));
    await tester.tap(find.byKey(const Key('save-eepsite-settings')));
    await tester.tap(find.byKey(const Key('site-row-why2p-docs')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('inspector-tab-settings')));
    await tester.pump();
    await tester.enterText(
      find.byKey(const Key('setting-custom-404')),
      'docs-draft.html',
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(
      tester
          .widget<TextField>(find.byKey(const Key('setting-custom-404')))
          .controller!
          .text,
      'docs-draft.html',
    );

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });
}
