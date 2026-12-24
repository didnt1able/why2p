import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'app_controller.dart';
import 'login_page.dart';
import 'setup_page.dart';
import 'shell.dart';
import 'theme.dart';

const windowChannel = MethodChannel('i2pd_desktop/window');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  const demo = bool.fromEnvironment('DEMO');
  final controller = AppController(demo: demo);
  runApp(I2pdDesktopApp(controller: controller));
  await controller.boot();
  if (demo) {
    controller.setTheme(ThemeMode.dark);
  }
}

class I2pdDesktopApp extends StatefulWidget {
  const I2pdDesktopApp({super.key, required this.controller});
  final AppController controller;

  @override
  State<I2pdDesktopApp> createState() => _I2pdDesktopAppState();
}

class _I2pdDesktopAppState extends State<I2pdDesktopApp>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.controller.addListener(_onChange);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.controller.removeListener(_onChange);
    widget.controller.shutdown();
    super.dispose();
  }

  void _onChange() => setState(() {});

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.detached) {
      widget.controller.shutdown();
    }
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'I2P Desktop',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(widget.controller.accent),
      darkTheme: AppTheme.dark(widget.controller.accent),
      themeMode: widget.controller.themeMode,
      home: widget.controller.needsSetup
          ? SetupPage(controller: widget.controller)
          : widget.controller.needsLogin
          ? LoginPage(controller: widget.controller)
          : AppShell(controller: widget.controller),
    );
  }
}
