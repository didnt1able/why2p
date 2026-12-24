import 'package:flutter_test/flutter_test.dart';
import 'package:i2pd_desktop/app_controller.dart';
import 'package:i2pd_desktop/main.dart';
import 'package:i2pd_desktop/models.dart';
import 'package:material_ui/material_ui.dart';

Future<AppController> _pumpSettings(
  WidgetTester tester,
  UpdateStatus status, {
  bool webMode = false,
}) async {
  tester.view.physicalSize = const Size(1500, 1400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  final controller = AppController(demo: true);
  await controller.boot();
  controller.webMode = webMode;
  controller.authenticated = true;
  controller.setTheme(ThemeMode.dark);
  controller.updateStatus = status;
  await tester.pumpWidget(I2pdDesktopApp(controller: controller));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
  await tester.tap(find.byKey(const Key('nav-settings')));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
  return controller;
}

void main() {
  test('parses update status json', () {
    final status = UpdateStatus.fromJson({
      'currentVersion': 'v0.2.1',
      'latestVersion': 'v0.2.2',
      'updateAvailable': true,
      'releaseNotes': 'Fixes',
      'assetSize': 23607800,
      'canSelfUpdate': true,
      'state': 'available',
      'downloadedBytes': 10,
      'totalBytes': 20,
    });
    expect(status.pillLabel, 'Update available');
    expect(status.progress, 0.5);
    expect(status.busy, isFalse);
  });

  testWidgets('settings updates card shows up to date', (tester) async {
    await _pumpSettings(
      tester,
      UpdateStatus(
        currentVersion: 'v0.2.1',
        latestVersion: 'v0.2.1',
        state: 'up_to_date',
      ),
    );
    expect(find.byKey(const Key('updates-card')), findsOneWidget);
    expect(find.text('Updates'), findsOneWidget);
    expect(find.byKey(const Key('updates-current-version')), findsOneWidget);
    expect(find.text('v0.2.1'), findsWidgets);
    expect(find.text('Up to date'), findsOneWidget);
    expect(find.byKey(const Key('updates-check')), findsOneWidget);
    expect(find.text('Services & bridges'), findsOneWidget);
    expect(find.text('Backup & Restore'), findsOneWidget);
  });

  testWidgets('settings updates card shows available release notes', (
    tester,
  ) async {
    await _pumpSettings(
      tester,
      UpdateStatus(
        currentVersion: 'v0.2.1',
        latestVersion: 'v0.2.2',
        updateAvailable: true,
        releaseName: 'v0.2.2',
        releaseUrl: 'https://github.com/didnt1able/why2p/releases/tag/v0.2.2',
        releaseNotes: 'Adds the AppImage updater.',
        assetName: 'I2PD-Desktop-x86_64.AppImage',
        assetSize: 23607800,
        canSelfUpdate: true,
        state: 'available',
      ),
    );
    expect(find.text('Update available'), findsOneWidget);
    expect(find.text('Latest release v0.2.2'), findsOneWidget);
    expect(find.byKey(const Key('updates-install')), findsOneWidget);
    expect(find.text('Download & install'), findsOneWidget);
    await tester.tap(find.byKey(const Key('updates-notes-toggle')));
    await tester.pump();
    expect(find.byKey(const Key('updates-notes')), findsOneWidget);
    expect(find.text('Adds the AppImage updater.'), findsOneWidget);
  });

  testWidgets('settings updates card shows download progress', (tester) async {
    await _pumpSettings(
      tester,
      UpdateStatus(
        currentVersion: 'v0.2.1',
        latestVersion: 'v0.2.2',
        updateAvailable: true,
        assetSize: 1000,
        canSelfUpdate: true,
        state: 'downloading',
        downloadedBytes: 250,
        totalBytes: 1000,
      ),
    );
    expect(find.text('Downloading…'), findsOneWidget);
    expect(find.byKey(const Key('updates-progress')), findsOneWidget);
    expect(find.byKey(const Key('updates-progress-label')), findsOneWidget);
    expect(find.textContaining('25%'), findsOneWidget);
  });

  test('demo restart after update does not request exit', () async {
    final controller = AppController(demo: true);
    await controller.boot();
    await controller.restartAfterUpdate();
    expect(controller.exitRequested, isFalse);
  });

  testWidgets('update restart exit request quits even with close-to-tray', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1500, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final calls = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      windowChannel,
      (call) async {
        calls.add(call.method);
        return true;
      },
    );
    addTearDown(() {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        windowChannel,
        null,
      );
    });

    final controller = AppController(demo: true);
    await controller.boot();
    controller.settings.minimizeToTray = true;
    controller.trayAvailable = true;
    await tester.pumpWidget(I2pdDesktopApp(controller: controller));
    await tester.pump();
    controller.exitRequested = true;
    controller.notifyListeners();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(calls, containsAllInOrder(['quit', 'exit']));
    expect(calls.where((method) => method == 'quit'), hasLength(1));
    expect(calls.where((method) => method == 'exit'), hasLength(1));
  });

  testWidgets('settings updates card shows restart action', (tester) async {
    await _pumpSettings(
      tester,
      UpdateStatus(
        currentVersion: 'v0.2.1',
        latestVersion: 'v0.2.2',
        updateAvailable: true,
        canSelfUpdate: true,
        state: 'ready_to_restart',
      ),
    );
    expect(find.text('Ready to restart'), findsOneWidget);
    expect(find.byKey(const Key('updates-restart')), findsOneWidget);
    expect(find.text('Restart to apply update'), findsOneWidget);
    expect(find.byKey(const Key('updates-restart-note')), findsOneWidget);
  });

  testWidgets('settings updates card falls back when not an AppImage', (
    tester,
  ) async {
    await _pumpSettings(
      tester,
      UpdateStatus(
        currentVersion: 'dev',
        latestVersion: 'v0.2.1',
        updateAvailable: true,
        releaseUrl: 'https://github.com/didnt1able/why2p/releases/tag/v0.2.1',
        releaseNotes: 'Current release.',
        assetSize: 23607800,
        canSelfUpdate: false,
        state: 'available',
      ),
    );
    expect(find.byKey(const Key('updates-open-release')), findsOneWidget);
    expect(find.text('Open release page'), findsOneWidget);
    expect(find.byKey(const Key('updates-appimage-note')), findsOneWidget);
    expect(find.byKey(const Key('updates-install')), findsNothing);
  });

  testWidgets('settings updates card checks GitHub in WebUI mode', (
    tester,
  ) async {
    await _pumpSettings(
      tester,
      UpdateStatus(
        currentVersion: 'v0.4.1',
        latestVersion: 'v0.4.1',
        state: 'up_to_date',
        canSelfUpdate: false,
      ),
      webMode: true,
    );
    expect(find.byKey(const Key('updates-card')), findsOneWidget);
    expect(find.byKey(const Key('updates-current-version')), findsOneWidget);
    expect(find.text('v0.4.1'), findsWidgets);
    expect(find.text('Up to date'), findsOneWidget);
    expect(find.byKey(const Key('updates-check')), findsOneWidget);
    expect(find.text('Check for updates'), findsOneWidget);
    expect(find.byKey(const Key('updates-container-note')), findsOneWidget);
    expect(find.textContaining('podman compose pull'), findsOneWidget);
    expect(find.textContaining('podman auto-update'), findsOneWidget);
    expect(find.byKey(const Key('updates-install')), findsNothing);
    expect(find.byKey(const Key('updates-appimage-note')), findsNothing);
  });

  testWidgets('settings updates card shows container update instructions', (
    tester,
  ) async {
    await _pumpSettings(
      tester,
      UpdateStatus(
        currentVersion: 'v0.4.1',
        latestVersion: 'v0.4.2',
        updateAvailable: true,
        releaseName: 'v0.4.2',
        releaseUrl: 'https://github.com/didnt1able/why2p/releases/tag/v0.4.2',
        releaseNotes: 'WebUI container update checker.',
        canSelfUpdate: false,
        state: 'available',
      ),
      webMode: true,
    );
    expect(find.text('Update available'), findsOneWidget);
    expect(find.text('Latest release v0.4.2'), findsOneWidget);
    expect(find.byKey(const Key('updates-open-release')), findsOneWidget);
    expect(find.text('Open release page'), findsOneWidget);
    expect(find.byKey(const Key('updates-container-note')), findsOneWidget);
    expect(find.textContaining('podman compose pull'), findsOneWidget);
    expect(find.textContaining('docker compose pull'), findsOneWidget);
    expect(find.textContaining('podman auto-update'), findsOneWidget);
    expect(find.byKey(const Key('updates-install')), findsNothing);
    expect(find.byKey(const Key('updates-asset-size')), findsNothing);
    await tester.tap(find.byKey(const Key('updates-notes-toggle')));
    await tester.pump();
    expect(find.byKey(const Key('updates-notes')), findsOneWidget);
    expect(find.text('WebUI container update checker.'), findsOneWidget);
  });
}
