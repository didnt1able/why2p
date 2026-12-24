bool get isFlutterTest => false;

bool get isDesktopOS => false;

bool pathIsDirectory(String path) =>
    path.endsWith('/') || path.endsWith(r'\');

Future<String?> materializeDroppedBytes(String name, List<int> bytes) async =>
    null;
