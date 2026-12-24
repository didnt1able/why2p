import 'package:flutter_test/flutter_test.dart';
import 'package:i2pd_desktop/app_controller.dart';
import 'package:i2pd_desktop/main.dart';
import 'package:i2pd_desktop/password_rules.dart';
import 'package:i2pd_desktop/setup_page.dart';
import 'package:i2pd_desktop/theme.dart';
import 'package:material_ui/material_ui.dart';

Future<AppController> _setupController() async {
  final controller = AppController(demo: true);
  await controller.boot();
  controller.needsSetup = true;
  controller.webMode = true;
  controller.authenticated = false;
  controller.setTheme(ThemeMode.dark);
  return controller;
}

void main() {
  test('password strength scores empty, short, and mixed secrets', () {
    expect(scorePassword(''), PasswordStrength.empty);
    expect(scorePassword('short'), PasswordStrength.weak);
    expect(scorePassword('longenough'), PasswordStrength.fair);
    expect(scorePassword('GoodPass12'), PasswordStrength.good);
    expect(scorePassword('GoodPass12!x'), PasswordStrength.strong);
  });

  test('password validator uses rune count and UTF-8 byte length', () {
    expect(validateNewPassword('😀😀😀😀😀😀😀😀', '😀😀😀😀😀😀😀😀'), isNull);
    expect(
      validateNewPassword('😀😀😀😀', '😀😀😀😀'),
      'Password must be at least 8 characters',
    );
    expect(validateNewPassword('a' * 73, 'a' * 73), 'Password is too long');
  });

  testWidgets('first-launch splash matches the glass setup mockup', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final controller = await _setupController();
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        darkTheme: AppTheme.dark(),
        themeMode: ThemeMode.dark,
        home: SetupPage(controller: controller),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byKey(const Key('first-launch-card')), findsOneWidget);
    expect(find.text('Welcome — set your password'), findsOneWidget);
    expect(find.text('First launch'), findsOneWidget);
    expect(find.byKey(const Key('first-launch-password')), findsOneWidget);
    expect(find.byKey(const Key('first-launch-confirm')), findsOneWidget);
    expect(find.byKey(const Key('first-launch-submit')), findsOneWidget);
    expect(find.text('Only a hash is stored in /data'), findsOneWidget);
  });

  testWidgets('first-launch splash validates length and mismatched passwords', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final controller = await _setupController();
    await tester.pumpWidget(I2pdDesktopApp(controller: controller));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    await tester.enterText(
      find.byKey(const Key('first-launch-password')),
      'short',
    );
    await tester.enterText(
      find.byKey(const Key('first-launch-confirm')),
      'short',
    );
    await tester.tap(find.byKey(const Key('first-launch-submit')));
    await tester.pump();
    expect(find.byKey(const Key('first-launch-error')), findsOneWidget);
    expect(find.text('Password must be at least 8 characters'), findsOneWidget);
    expect(controller.needsSetup, isTrue);

    await tester.enterText(
      find.byKey(const Key('first-launch-password')),
      'GoodPass12',
    );
    await tester.enterText(
      find.byKey(const Key('first-launch-confirm')),
      'GoodPass99',
    );
    await tester.pump();
    expect(find.byKey(const Key('first-launch-mismatch')), findsOneWidget);
    await tester.tap(find.byKey(const Key('first-launch-submit')));
    await tester.pump();
    expect(find.text('Passwords do not match'), findsWidgets);
    expect(controller.needsSetup, isTrue);
  });

  testWidgets('successful first-launch setup opens the dashboard', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final controller = await _setupController();
    await tester.pumpWidget(I2pdDesktopApp(controller: controller));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byKey(const Key('first-launch-card')), findsOneWidget);

    await tester.enterText(
      find.byKey(const Key('first-launch-password')),
      'GoodPass12',
    );
    await tester.enterText(
      find.byKey(const Key('first-launch-confirm')),
      'GoodPass12',
    );
    await tester.pump();
    expect(find.byKey(const Key('first-launch-match')), findsOneWidget);
    expect(find.text('Good'), findsOneWidget);

    await tester.tap(find.byKey(const Key('first-launch-submit')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(controller.needsSetup, isFalse);
    expect(controller.authenticated, isTrue);
    expect(find.byKey(const Key('first-launch-card')), findsNothing);
    expect(find.text('Proxy'), findsWidgets);
  });
}
