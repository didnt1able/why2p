import 'dart:io';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import 'torrent_drop.dart';

bool get desktopFileDropEnabled {
  if (kIsWeb) return false;
  if (Platform.environment.containsKey('FLUTTER_TEST')) return false;
  return Platform.isLinux || Platform.isWindows || Platform.isMacOS;
}

Future<List<DroppedPath>> droppedPathsFromDetails(DropDetails details) async {
  final paths = <DroppedPath>[];
  final seen = <String>{};

  void add(String? raw, {required bool isDirectory}) {
    if (raw == null) return;
    final path = normalizeDroppedPath(raw);
    if (path.isEmpty || !seen.add(path)) return;
    paths.add(DroppedPath(path, isDirectory: isDirectory));
  }

  for (final item in details.items) {
    switch (item) {
      case DropFileItem():
        final local = item.localPath;
        if (local != null && local.trim().isNotEmpty) {
          add(local, isDirectory: false);
        } else {
          add(await _materializeDroppedFile(item), isDirectory: false);
        }
      case DropDirectoryItem():
        add(item.localPath, isDirectory: true);
      case DropStringItem():
        for (final line in item.value.split(RegExp(r'\r?\n'))) {
          final value = line.trim();
          if (value.isEmpty || value.startsWith('#')) continue;
          add(value, isDirectory: false);
        }
    }
  }
  return paths;
}

Future<String?> _materializeDroppedFile(DropFileItem item) async {
  try {
    final dir = await Directory.systemTemp.createTemp('i2pd-drop-');
    final name = item.name.trim().isEmpty ? 'dropped-file' : item.name;
    final dest = File('${dir.path}/$name');
    await dest.writeAsBytes(await item.file.readAsBytes(), flush: true);
    return dest.path;
  } catch (_) {
    return null;
  }
}

class TorrentDropCard extends StatefulWidget {
  const TorrentDropCard({
    super.key,
    required this.hint,
    required this.hintKey,
    required this.onDropped,
    required this.child,
    this.acceptedKinds = const {DropItemKind.file, DropItemKind.directory},
  });

  final String hint;
  final Key hintKey;
  final Future<void> Function(List<DroppedPath> paths) onDropped;
  final Widget child;
  final Set<DropItemKind> acceptedKinds;

  @override
  State<TorrentDropCard> createState() => TorrentDropCardState();
}

class TorrentDropCardState extends State<TorrentDropCard> {
  bool hovering = false;

  @visibleForTesting
  void debugSetHovering(bool value) {
    setState(() => hovering = value);
  }

  @visibleForTesting
  Future<void> debugDrop(List<DroppedPath> paths) {
    return widget.onDropped(paths);
  }

  void _setHovering(bool value) {
    if (hovering == value) return;
    setState(() => hovering = value);
  }

  Future<void> _onDrop(DropDetails details) async {
    _setHovering(false);
    await widget.onDropped(await droppedPathsFromDetails(details));
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final highlighted = AnimatedContainer(
      duration: const Duration(milliseconds: 120),
      decoration: BoxDecoration(
        color: hovering
            ? scheme.primary.withValues(alpha: 0.10)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: hovering ? scheme.primary : Colors.transparent,
          width: hovering ? 1.6 : 0,
        ),
      ),
      child: Stack(
        children: [
          widget.child,
          if (hovering)
            Positioned.fill(
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: scheme.primary.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Align(
                    alignment: Alignment.bottomCenter,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
                      child: Text(
                        widget.hint,
                        key: widget.hintKey,
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.labelLarge?.copyWith(
                          color: scheme.primary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );

    if (!desktopFileDropEnabled) return highlighted;

    return DropTarget(
      acceptedKinds: widget.acceptedKinds,
      onEnter: (_) => _setHovering(true),
      onLeave: () => _setHovering(false),
      onDrop: _onDrop,
      child: highlighted,
    );
  }
}
