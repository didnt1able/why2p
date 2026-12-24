import 'dart:io';

/// A filesystem path received from a desktop drag-and-drop gesture.
class DroppedPath {
  const DroppedPath(this.path, {this.isDirectory = false});

  final String path;
  final bool isDirectory;

  String get name {
    final trimmed = path.endsWith('/') && path.length > 1
        ? path.substring(0, path.length - 1)
        : path;
    final slash = trimmed.lastIndexOf('/');
    final backslash = trimmed.lastIndexOf(r'\');
    final index = slash > backslash ? slash : backslash;
    return index >= 0 ? trimmed.substring(index + 1) : trimmed;
  }
}

class TorrentDropDecision {
  const TorrentDropDecision({required this.accepted, this.message});

  final List<String> accepted;
  final String? message;

  bool get hasAccepted => accepted.isNotEmpty;
}

String normalizeDroppedPath(String raw) {
  final value = raw.trim();
  if (value.isEmpty) return '';
  if (value.startsWith('file:')) {
    try {
      return Uri.parse(value).toFilePath();
    } catch (_) {
      return value;
    }
  }
  return value;
}

bool looksLikeDirectory(DroppedPath item) {
  if (item.isDirectory) return true;
  try {
    return FileSystemEntity.typeSync(item.path, followLinks: true) ==
        FileSystemEntityType.directory;
  } catch (_) {
    return false;
  }
}

bool isTorrentFilePath(String path) {
  return path.toLowerCase().endsWith('.torrent');
}

TorrentDropDecision decideTorrentFileDrop(List<DroppedPath> items) {
  final accepted = <String>[];
  final rejected = <String>[];
  for (final item in items) {
    final path = normalizeDroppedPath(item.path);
    if (path.isEmpty) continue;
    if (looksLikeDirectory(item) || !isTorrentFilePath(path)) {
      rejected.add(item.name.isEmpty ? path : item.name);
      continue;
    }
    accepted.add(path);
  }
  if (accepted.isEmpty && rejected.isEmpty) {
    return const TorrentDropDecision(
      accepted: [],
      message: 'Drop a .torrent file here',
    );
  }
  if (rejected.isEmpty) {
    return TorrentDropDecision(accepted: accepted);
  }
  final skipped = rejected.join(', ');
  final message = accepted.isEmpty
      ? 'Drop a .torrent file. $skipped cannot be added here.'
      : 'Skipped $skipped because only .torrent files can be opened here.';
  return TorrentDropDecision(accepted: accepted, message: message);
}

TorrentDropDecision decideShareDrop(List<DroppedPath> items) {
  final accepted = <String>[];
  for (final item in items) {
    final path = normalizeDroppedPath(item.path);
    if (path.isEmpty) continue;
    accepted.add(path);
  }
  if (accepted.isEmpty) {
    return const TorrentDropDecision(
      accepted: [],
      message: 'Drop a file or folder to share',
    );
  }
  return TorrentDropDecision(accepted: accepted);
}

class ShareDialogDrop {
  const ShareDialogDrop({
    required this.path,
    required this.isDirectory,
    this.note,
  });

  final String path;
  final bool isDirectory;
  final String? note;
}

ShareDialogDrop? decideShareDialogDrop(List<DroppedPath> items) {
  final usable = <DroppedPath>[];
  for (final item in items) {
    final path = normalizeDroppedPath(item.path);
    if (path.isEmpty) continue;
    usable.add(DroppedPath(path, isDirectory: item.isDirectory));
  }
  if (usable.isEmpty) return null;
  final first = usable.first;
  final extra = usable.length - 1;
  return ShareDialogDrop(
    path: first.path,
    isDirectory: looksLikeDirectory(first),
    note: extra > 0
        ? 'Using the first of ${usable.length} dropped items.'
        : null,
  );
}

bool sharePathLooksLikeDirectory(String path, {bool hintedDirectory = false}) {
  if (hintedDirectory) return true;
  final trimmed = path.trim();
  if (trimmed.isEmpty) return false;
  if (trimmed.endsWith('/') || trimmed.endsWith(r'\')) return true;
  return looksLikeDirectory(DroppedPath(normalizeDroppedPath(trimmed)));
}

String torrentActionError(Object error) {
  final text = error.toString();
  final jsonStart = text.indexOf('{');
  if (jsonStart >= 0) {
    final jsonText = text.substring(jsonStart);
    final match = RegExp(r'"error"\s*:\s*"([^"]*)"').firstMatch(jsonText);
    if (match != null && match.group(1)!.trim().isNotEmpty) {
      return match.group(1)!.trim();
    }
  }
  return text.replaceFirst(RegExp(r'^Exception:\s*'), '').trim();
}
