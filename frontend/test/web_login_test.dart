import 'package:flutter_test/flutter_test.dart';
import 'package:i2pd_desktop/app_controller.dart';
import 'package:i2pd_desktop/login_page.dart';
import 'package:i2pd_desktop/main.dart';
import 'package:i2pd_desktop/theme.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('web login screen matches the app theme and asks for a password', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final controller = AppController(demo: true);
    await controller.boot();
    controller.needsLogin = true;
    controller.webMode = true;
    controller.setTheme(ThemeMode.dark);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        darkTheme: AppTheme.dark(),
        themeMode: ThemeMode.dark,
        home: LoginPage(controller: controller),
      ),
    );
    await tester.pump();

    expect(find.byKey(const Key('web-login-card')), findsOneWidget);
    expect(find.byKey(const Key('web-login-password')), findsOneWidget);
    expect(find.byKey(const Key('web-login-submit')), findsOneWidget);
    expect(find.text('Sign in to the WebUI on this server.'), findsOneWidget);
  });

  testWidgets('webMode hides tray and open-folder actions', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1500, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final controller = AppController(demo: true);
    await controller.boot();
    controller.webMode = true;
    controller.authenticated = true;
    controller.setTheme(ThemeMode.dark);

    await tester.pumpWidget(I2pdDesktopApp(controller: controller));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Proxy'), findsWidgets);
    expect(find.byKey(const Key('sidebar-sign-out')), findsOneWidget);

    await tester.tap(find.byKey(const Key('nav-settings')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('updates-card')), findsOneWidget);
    expect(find.byKey(const Key('updates-check')), findsOneWidget);
    expect(find.byKey(const Key('updates-container-note')), findsOneWidget);
    expect(find.byKey(const Key('updates-install')), findsNothing);
    expect(find.text('Minimize to tray'), findsNothing);
    expect(find.byKey(const Key('web-sign-out')), findsOneWidget);

    await tester.tap(find.byKey(const Key('nav-browser')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Proxy & Remote Access'), findsOneWidget);
    expect(find.byKey(const Key('ssh-tunnel-card')), findsOneWidget);
    expect(find.text('Launch I2P Browser'), findsNothing);

    await tester.tap(find.byKey(const Key('nav-router')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Open config directory'), findsNothing);
    expect(find.text('Open data directory'), findsNothing);
  });
}
