import 'package:material_ui/material_ui.dart';

class PaletteAction {
  const PaletteAction(this.id, this.label, this.run);
  final String id;
  final String label;
  final VoidCallback run;
}

Future<void> showCommandPalette(
  BuildContext context,
  List<PaletteAction> actions,
) async {
  await showDialog<void>(
    context: context,
    builder: (ctx) => _PaletteDialog(actions: actions),
  );
}

class _PaletteDialog extends StatefulWidget {
  const _PaletteDialog({required this.actions});
  final List<PaletteAction> actions;
  @override
  State<_PaletteDialog> createState() => _PaletteDialogState();
}

class _PaletteDialogState extends State<_PaletteDialog> {
  String query = '';

  @override
  Widget build(BuildContext context) {
    final filtered = widget.actions
        .where((a) => a.label.toLowerCase().contains(query.toLowerCase()))
        .toList();
    return AlertDialog(
      title: const Text('Command palette'),
      content: SizedBox(
        width: 520,
        height: 420,
        child: Column(
          children: [
            TextField(
              key: const Key('palette-search'),
              autofocus: true,
              decoration: const InputDecoration(labelText: 'Jump to a command'),
              onChanged: (v) => setState(() => query = v),
            ),
            const SizedBox(height: 12),
            Expanded(
              child: ListView(
                children: [
                  for (final action in filtered)
                    ListTile(
                      key: Key('palette-${action.id}'),
                      title: Text(action.label),
                      onTap: () {
                        Navigator.pop(context);
                        action.run();
                      },
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
