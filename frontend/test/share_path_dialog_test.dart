import 'package:flutter_test/flutter_test.dart';
import 'package:i2pd_desktop/app_controller.dart';
import 'package:i2pd_desktop/main.dart';
import 'package:i2pd_desktop/share_path_dialog.dart';
import 'package:i2pd_desktop/theme.dart';
import 'package:i2pd_desktop/torrent_drop.dart';
import 'package:material_ui/material_ui.dart';

Future<void> _openCreateDialog(WidgetTester tester, AppController controller) async {
  await tester.pumpWidget(I2pdDesktopApp(controller: controller));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
  await tester.tap(find.byIcon(Icons.download_outlined));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
  await tester.tap(find.byKey(const Key('torrent-choose-share')));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

SharePathDialogState _dialogState(WidgetTester tester) {
  return tester.state<SharePathDialogState>(find.byType(SharePathDialog));
}

void _expectNoOverflow(WidgetTester tester) {
  final errors = <Object>[];
  dynamic ex;
  while ((ex = tester.takeException()) != null) {
    errors.add(ex);
  }
  expect(errors, isEmpty, reason: 'Create dialog overflowed: $errors');
}

void main() {
  testWidgets('create dialog dropzone shows idle copy and path field', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final controller = AppController(demo: true);
    await controller.boot();
    controller.setTheme(ThemeMode.dark);
    await _openCreateDialog(tester, controller);

    expect(find.byKey(const Key('torrent-share-dialog')), findsOneWidget);
    expect(find.byKey(const Key('torrent-share-dropzone')), findsOneWidget);
    expect(find.byKey(const Key('torrent-share-dropzone-idle')), findsOneWidget);
    expect(find.text('Drag & drop a file or folder here'), findsOneWidget);
    expect(find.text('Or enter a path below'), findsOneWidget);
    expect(find.byKey(const Key('torrent-path-field')), findsOneWidget);
    expect(find.text('File or folder to share'), findsOneWidget);
    expect(find.byKey(const Key('torrent-share-selected')), findsNothing);
    _expectNoOverflow(tester);
  });

  testWidgets('create dialog dropzone highlights on drag enter and exit', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final controller = AppController(demo: true);
    await controller.boot();
    controller.setTheme(ThemeMode.dark);
    await _openCreateDialog(tester, controller);

    final dialog = _dialogState(tester);
    dialog.debugSetHovering(true);
    await tester.pump();
    expect(find.byKey(const Key('torrent-share-dropzone-hover')), findsOneWidget);
    expect(find.text('Drop to select for torrent'), findsOneWidget);
    expect(find.text('Drag & drop a file or folder here'), findsNothing);

    dialog.debugSetHovering(false);
    await tester.pump();
    expect(find.byKey(const Key('torrent-share-dropzone-idle')), findsOneWidget);
    expect(find.text('Drop to select for torrent'), findsNothing);
    _expectNoOverflow(tester);
  });

  testWidgets('dropping a folder fills the path field and selected pill', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final controller = AppController(demo: true);
    await controller.boot();
    controller.setTheme(ThemeMode.dark);
    await _openCreateDialog(tester, controller);

    await _dialogState(tester).debugDrop(const [
      DroppedPath('/tmp/share-folder', isDirectory: true),
      DroppedPath('/tmp/notes.txt'),
    ]);
    await tester.pump();

    expect(
      tester
          .widget<TextField>(find.byKey(const Key('torrent-path-field')))
          .controller!
          .text,
      '/tmp/share-folder',
    );
    expect(find.byKey(const Key('torrent-share-selected')), findsOneWidget);
    expect(find.text('share-folder'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('torrent-share-dialog')),
        matching: find.byIcon(Icons.folder_outlined),
      ),
      findsOneWidget,
    );
    expect(find.byKey(const Key('torrent-share-drop-note')), findsOneWidget);
    expect(find.textContaining('first of 2'), findsOneWidget);
    _expectNoOverflow(tester);
  });

  testWidgets('clear button and manual typing stay in sync with the dropzone', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final controller = AppController(demo: true);
    await controller.boot();
    controller.setTheme(ThemeMode.dark);
    await _openCreateDialog(tester, controller);

    await tester.enterText(
      find.byKey(const Key('torrent-path-field')),
      '/tmp/typed-notes.txt',
    );
    await tester.pump();
    expect(find.byKey(const Key('torrent-share-selected')), findsOneWidget);
    expect(find.text('typed-notes.txt'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('torrent-share-dialog')),
        matching: find.byIcon(Icons.insert_drive_file_outlined),
      ),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const Key('torrent-share-clear')));
    await tester.pump();
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('torrent-path-field')))
          .controller!
          .text,
      isEmpty,
    );
    expect(find.byKey(const Key('torrent-share-dropzone-idle')), findsOneWidget);
    expect(find.byKey(const Key('torrent-share-selected')), findsNothing);

    await tester.enterText(
      find.byKey(const Key('torrent-path-field')),
      '/tmp/manual-share/',
    );
    await tester.pump();
    expect(find.text('manual-share'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('torrent-share-dialog')),
        matching: find.byIcon(Icons.folder_outlined),
      ),
      findsOneWidget,
    );

    await tester.enterText(
      find.byKey(const Key('torrent-path-field')),
      '/tmp/manual-share',
    );
    await tester.pump();
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('torrent-path-field')))
          .controller!
          .text,
      '/tmp/manual-share',
    );
    await tester.tap(find.byKey(const Key('torrent-path-confirm')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('torrent-share-dialog')), findsNothing);
    expect(find.text('Created torrent'), findsOneWidget);
    expect(
      controller.torrents.any((item) => item['name'] == 'manual-share'),
      isTrue,
    );
    _expectNoOverflow(tester);
  });

  testWidgets('create dialog stays overflow-free at compact window size', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(820, 680);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final controller = AppController(demo: true);
    await controller.boot();
    controller.setTheme(ThemeMode.dark);
    await _openCreateDialog(tester, controller);
    _expectNoOverflow(tester);

    await _dialogState(tester).debugDrop(const [
      DroppedPath('/tmp/compact-share-folder', isDirectory: true),
    ]);
    await tester.pump();
    expect(find.byKey(const Key('torrent-share-selected')), findsOneWidget);
    _expectNoOverflow(tester);

    _dialogState(tester).debugSetHovering(true);
    await tester.pump();
    expect(find.text('Drop to select for torrent'), findsOneWidget);
    _expectNoOverflow(tester);
  });

  testWidgets('isolated share dialog uses the dark theme dropzone', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        home: Builder(
          builder: (context) {
            return Scaffold(
              body: Center(
                child: FilledButton(
                  onPressed: () {
                    showDialog<String>(
                      context: context,
                      builder: (_) => const SharePathDialog(),
                    );
                  },
                  child: const Text('Open'),
                ),
              ),
            );
          },
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Drag & drop a file or folder here'), findsOneWidget);
    expect(find.byKey(const Key('torrent-path-field')), findsOneWidget);
    _expectNoOverflow(tester);
  });
}
