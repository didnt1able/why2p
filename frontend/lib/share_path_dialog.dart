import 'package:desktop_drop/desktop_drop.dart';
import 'package:material_ui/material_ui.dart';

import 'torrent_drop.dart';
import 'torrent_drop_card.dart';

class SharePathDialog extends StatefulWidget {
  const SharePathDialog({super.key, this.initial = ''});

  final String initial;

  @override
  State<SharePathDialog> createState() => SharePathDialogState();
}

class SharePathDialogState extends State<SharePathDialog> {
  late final TextEditingController field;
  bool hovering = false;
  bool selectedIsDirectory = false;
  String? dropNote;

  @override
  void initState() {
    super.initState();
    field = TextEditingController(text: widget.initial);
    selectedIsDirectory = sharePathLooksLikeDirectory(widget.initial);
    field.addListener(_onTyped);
  }

  @override
  void dispose() {
    field.removeListener(_onTyped);
    field.dispose();
    super.dispose();
  }

  void _onTyped() {
    final nextDirectory = sharePathLooksLikeDirectory(field.text);
    if (nextDirectory == selectedIsDirectory && dropNote == null) {
      setState(() {});
      return;
    }
    setState(() {
      selectedIsDirectory = nextDirectory;
      dropNote = null;
    });
  }

  void _setHovering(bool value) {
    if (hovering == value) return;
    setState(() => hovering = value);
  }

  @visibleForTesting
  void debugSetHovering(bool value) => _setHovering(value);

  @visibleForTesting
  Future<void> debugDrop(List<DroppedPath> paths) => _applyDrop(paths);

  Future<void> _onNativeDrop(DropDetails details) async {
    _setHovering(false);
    try {
      await _applyDrop(await droppedPathsFromDetails(details));
    } catch (_) {
      if (!mounted) return;
      setState(() => dropNote = 'Could not read the dropped file or folder.');
    }
  }

  Future<void> _applyDrop(List<DroppedPath> paths) async {
    final decision = decideShareDialogDrop(paths);
    if (decision == null) {
      setState(() {
        hovering = false;
        dropNote = 'Drop a file or folder to share';
      });
      return;
    }
    field.removeListener(_onTyped);
    field.text = decision.path;
    field.selection = TextSelection.collapsed(offset: decision.path.length);
    field.addListener(_onTyped);
    setState(() {
      hovering = false;
      selectedIsDirectory = decision.isDirectory;
      dropNote = decision.note;
    });
  }

  void _clearSelection() {
    field.removeListener(_onTyped);
    field.clear();
    field.addListener(_onTyped);
    setState(() {
      selectedIsDirectory = false;
      dropNote = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.sizeOf(context);
    final width = (media.width - 80).clamp(280.0, 440.0);
    final scheme = Theme.of(context).colorScheme;
    final selectedPath = field.text.trim();

    Widget content = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SharePathDropZone(
          hovering: hovering,
          selectedPath: selectedPath,
          selectedIsDirectory: selectedIsDirectory,
          onClear: selectedPath.isEmpty ? null : _clearSelection,
        ),
        if (dropNote != null) ...[
          const SizedBox(height: 8),
          Text(
            dropNote!,
            key: const Key('torrent-share-drop-note'),
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
        const SizedBox(height: 12),
        TextField(
          key: const Key('torrent-path-field'),
          controller: field,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'File or folder to share',
          ),
          onSubmitted: (value) => Navigator.pop(context, value),
        ),
      ],
    );

    if (desktopFileDropEnabled) {
      content = DropTarget(
        acceptedKinds: const {DropItemKind.file, DropItemKind.directory},
        onEnter: (_) => _setHovering(true),
        onLeave: () => _setHovering(false),
        onDrop: _onNativeDrop,
        child: content,
      );
    }

    return AlertDialog(
      key: const Key('torrent-share-dialog'),
      title: const Text('Share a file or folder'),
      content: SizedBox(
        width: width,
        child: SingleChildScrollView(child: content),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const Key('torrent-path-confirm'),
          onPressed: () => Navigator.pop(context, field.text),
          child: const Text('Create torrent'),
        ),
      ],
    );
  }
}

class SharePathDropZone extends StatelessWidget {
  const SharePathDropZone({
    super.key,
    required this.hovering,
    required this.selectedPath,
    required this.selectedIsDirectory,
    this.onClear,
  });

  final bool hovering;
  final String selectedPath;
  final bool selectedIsDirectory;
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final hasSelection = selectedPath.trim().isNotEmpty;
    final borderColor = hovering ? scheme.primary : scheme.outlineVariant;
    final fill = hovering
        ? scheme.primary.withValues(alpha: 0.14)
        : scheme.surfaceContainerHighest.withValues(alpha: 0.35);

    return CustomPaint(
      key: const Key('torrent-share-dropzone'),
      painter: _DashedRRectPainter(
        color: borderColor,
        radius: 14,
        strokeWidth: hovering ? 2 : 1.4,
      ),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        constraints: const BoxConstraints(minHeight: 118),
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
        decoration: BoxDecoration(
          color: fill,
          borderRadius: BorderRadius.circular(14),
        ),
        child: hovering
            ? _hoverBody(context)
            : hasSelection
            ? _selectedBody(context)
            : _idleBody(context),
      ),
    );
  }

  Widget _idleBody(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      key: const Key('torrent-share-dropzone-idle'),
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          Icons.drive_folder_upload_outlined,
          size: 32,
          color: scheme.primary,
        ),
        const SizedBox(height: 8),
        Text(
          'Drag & drop a file or folder here',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.titleSmall,
        ),
        const SizedBox(height: 4),
        Text(
          'Or enter a path below',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
            color: scheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }

  Widget _hoverBody(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      key: const Key('torrent-share-dropzone-hover'),
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.file_download_outlined, size: 32, color: scheme.primary),
        const SizedBox(height: 8),
        Text(
          'Drop to select for torrent',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.titleSmall?.copyWith(
            color: scheme.primary,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }

  Widget _selectedBody(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final name = DroppedPath(selectedPath).name;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Align(
          alignment: Alignment.center,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 360),
            child: Material(
              key: const Key('torrent-share-selected'),
              color: scheme.secondaryContainer,
              borderRadius: BorderRadius.circular(999),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(10, 6, 4, 6),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      selectedIsDirectory
                          ? Icons.folder_outlined
                          : Icons.insert_drive_file_outlined,
                      size: 18,
                      color: scheme.onSecondaryContainer,
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        name.isEmpty ? selectedPath : name,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: scheme.onSecondaryContainer),
                      ),
                    ),
                    IconButton(
                      key: const Key('torrent-share-clear'),
                      tooltip: 'Clear selection',
                      visualDensity: VisualDensity.compact,
                      onPressed: onClear,
                      icon: Icon(
                        Icons.close,
                        size: 16,
                        color: scheme.onSecondaryContainer,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Text(
          'Or enter a path below',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
            color: scheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

class _DashedRRectPainter extends CustomPainter {
  const _DashedRRectPainter({
    required this.color,
    required this.radius,
    required this.strokeWidth,
  });

  final Color color;
  final double radius;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth;
    final rrect = RRect.fromRectAndRadius(
      Offset.zero & size,
      Radius.circular(radius),
    );
    final path = Path()..addRRect(rrect);
    const dash = 6.0;
    const gap = 4.0;
    for (final metric in path.computeMetrics()) {
      var distance = 0.0;
      while (distance < metric.length) {
        final next = (distance + dash).clamp(0.0, metric.length);
        canvas.drawPath(metric.extractPath(distance, next), paint);
        distance += dash + gap;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DashedRRectPainter oldDelegate) {
    return oldDelegate.color != color ||
        oldDelegate.radius != radius ||
        oldDelegate.strokeWidth != strokeWidth;
  }
}
