import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import 'fs_stub.dart';
import 'torrent_drop.dart';

bool get desktopFileDropEnabled {
  if (kIsWeb) return false;
  if (isFlutterTest) return false;
  return isDesktopOS;
}

bool fileDropEnabled({required bool allowWebDrop}) {
  if (kIsWeb) return allowWebDrop;
  return desktopFileDropEnabled;
}

Future<List<DroppedPath>> droppedPathsFromDetails(DropDetails details) async {
  final paths = <DroppedPath>[];
  final seen = <String>{};

  void add(String? raw, {required bool isDirectory, List<int>? bytes}) {
    if (raw == null) return;
    final path = normalizeDroppedPath(raw);
    if (path.isEmpty || !seen.add(path)) return;
    paths.add(DroppedPath(path, isDirectory: isDirectory, bytes: bytes));
  }

  for (final item in details.items) {
    switch (item) {
      case DropFileItem():
        final local = item.localPath;
        if (local != null && local.trim().isNotEmpty && !kIsWeb) {
          add(local, isDirectory: false);
        } else {
          final bytes = await item.file.readAsBytes();
          if (kIsWeb) {
            add(item.name, isDirectory: false, bytes: bytes);
          } else {
            add(
              await materializeDroppedBytes(
                item.name.trim().isEmpty ? 'dropped-file' : item.name,
                bytes,
              ),
              isDirectory: false,
            );
          }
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

class TorrentDropCard extends StatefulWidget {
  const TorrentDropCard({
    super.key,
    required this.onDropped,
    required this.builder,
    this.onError,
    this.acceptedKinds = const {DropItemKind.file, DropItemKind.directory},
    this.allowWebDrop = false,
  });

  final Future<void> Function(List<DroppedPath> paths) onDropped;
  final Widget Function(bool hovering) builder;
  final Future<void> Function(Object error)? onError;
  final Set<DropItemKind> acceptedKinds;
  final bool allowWebDrop;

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
    try {
      await widget.onDropped(await droppedPathsFromDetails(details));
    } catch (error) {
      final handler = widget.onError;
      if (handler != null) {
        await handler(error);
      }
    }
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
          width: 1.6,
        ),
      ),
      child: widget.builder(hovering),
    );

    if (!fileDropEnabled(allowWebDrop: widget.allowWebDrop)) return highlighted;

    return DropTarget(
      acceptedKinds: widget.acceptedKinds,
      onEnter: (_) => _setHovering(true),
      onLeave: () => _setHovering(false),
      onDrop: _onDrop,
      child: highlighted,
    );
  }
}
