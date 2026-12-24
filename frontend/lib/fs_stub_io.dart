import 'dart:io';

bool get isFlutterTest => Platform.environment.containsKey('FLUTTER_TEST');

bool get isDesktopOS =>
    Platform.isLinux || Platform.isWindows || Platform.isMacOS;

bool pathIsDirectory(String path) {
  try {
    return FileSystemEntity.typeSync(path, followLinks: true) ==
        FileSystemEntityType.directory;
  } catch (_) {
    return false;
  }
}

Future<String?> materializeDroppedBytes(String name, List<int> bytes) async {
  try {
    final dir = await Directory.systemTemp.createTemp('i2pd-drop-');
    final dest = File('${dir.path}/$name');
    await dest.writeAsBytes(bytes, flush: true);
    return dest.path;
  } catch (_) {
    return null;
  }
}
