import 'package:material_ui/material_ui.dart';

class AppNav extends InheritedWidget {
  const AppNav({
    super.key,
    required this.open,
    required this.current,
    required super.child,
  });

  final void Function(String page) open;
  final String current;

  static AppNav? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppNav>();

  static void go(BuildContext context, String page) {
    maybeOf(context)?.open(page);
  }

  @override
  bool updateShouldNotify(AppNav oldWidget) =>
      current != oldWidget.current || open != oldWidget.open;
}
