import 'dart:io';

Future<void> openExternalUrl(String url) async {
  try {
    await Process.run('xdg-open', [url]);
  } catch (_) {}
}
