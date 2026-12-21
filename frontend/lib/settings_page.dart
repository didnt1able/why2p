import 'package:material_ui/material_ui.dart';

import 'app_controller.dart';
import 'theme.dart';
import 'widgets.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key, required this.controller});
  final AppController controller;
  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  final passphrase = TextEditingController();
  final backupPath = TextEditingController(text: 'i2pd-backup.enc');
  String? backupStatus;

  @override
  void dispose() {
    passphrase.dispose();
    backupPath.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final s = c.settings;
    return PageFrame(
      title: 'Settings',
      child: ListView(
        children: [
          Text('Appearance', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          SegmentedButton<ThemeMode>(
            segments: const [
              ButtonSegment(value: ThemeMode.system, label: Text('System')),
              ButtonSegment(value: ThemeMode.light, label: Text('Light')),
              ButtonSegment(value: ThemeMode.dark, label: Text('Dark')),
            ],
            selected: {c.themeMode},
            onSelectionChanged: (v) => c.setTheme(v.first),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final entry in AppTheme.accents.entries)
                ChoiceChip(
                  key: Key('accent-${entry.key}'),
                  label: Text(entry.key),
                  selected: c.accent == entry.key,
                  onSelected: (_) => c.setAccent(entry.key),
                  avatar: CircleAvatar(backgroundColor: entry.value, radius: 8),
                ),
            ],
          ),
          const SizedBox(height: 20),
          SwitchListTile(
            title: const Text('Minimize to tray'),
            subtitle: Text(
              c.trayAvailable || c.demo
                  ? 'Keep i2pd running when the window is closed or minimized'
                  : 'Tray host not detected; closing the window still quits',
            ),
            value: s.minimizeToTray,
            onChanged: (v) {
              setState(() => s.minimizeToTray = v);
              c.persistSettings();
            },
          ),
          SwitchListTile(
            title: const Text('Desktop notifications'),
            subtitle: const Text(
              'Notify when the router is ready or an eepsite starts or stops',
            ),
            value: s.notifications,
            onChanged: (v) {
              setState(() => s.notifications = v);
              c.persistSettings();
            },
          ),
          SwitchListTile(
            key: const Key('start-on-login'),
            title: const Text('Start on login'),
            subtitle: const Text(
              'Writes ~/.config/autostart/i2pd-desktop.desktop',
            ),
            value: s.startOnLogin,
            onChanged: (v) {
              setState(() => s.startOnLogin = v);
              c.persistSettings();
            },
          ),
          SwitchListTile(
            title: const Text('Ephemeral browser sessions'),
            subtitle: const Text(
              'Launch a fresh temporary profile and wipe it when the browser exits',
            ),
            value: c.ephemeralBrowser,
            onChanged: (v) => setState(() => c.ephemeralBrowser = v),
          ),
          const SizedBox(height: 20),
          Text(
            'Backup & Restore',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          const Text(
            'Encrypted archive of destination keys, i2pd.conf, tunnels.conf, addressbook files, and eepsites.',
          ),
          const SizedBox(height: 8),
          TextField(
            key: const Key('backup-passphrase'),
            controller: passphrase,
            obscureText: true,
            decoration: const InputDecoration(labelText: 'Passphrase'),
          ),
          const SizedBox(height: 8),
          TextField(
            key: const Key('backup-path'),
            controller: backupPath,
            decoration: const InputDecoration(labelText: 'Backup file path'),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            children: [
              FilledButton(
                key: const Key('backup-export'),
                onPressed: () async {
                  if (passphrase.text.trim().isEmpty) {
                    setState(() => backupStatus = 'Passphrase is required');
                    return;
                  }
                  final api = c.api;
                  if (c.demo) {
                    setState(() => backupStatus = 'Demo backup ready');
                    return;
                  }
                  if (api == null) return;
                  try {
                    await api.exportBackup(
                      passphrase.text,
                      path: backupPath.text.trim(),
                    );
                    setState(() => backupStatus = 'Encrypted backup written');
                  } catch (e) {
                    setState(() => backupStatus = '$e');
                  }
                },
                child: const Text('Export backup'),
              ),
              OutlinedButton(
                key: const Key('backup-restore'),
                onPressed: () async {
                  if (passphrase.text.trim().isEmpty) {
                    setState(() => backupStatus = 'Passphrase is required');
                    return;
                  }
                  final api = c.api;
                  if (c.demo) {
                    setState(() => backupStatus = 'Demo restore complete');
                    return;
                  }
                  if (api == null) return;
                  try {
                    await api.restoreBackup(
                      passphrase.text,
                      path: backupPath.text.trim(),
                    );
                    setState(() => backupStatus = 'Backup restored');
                    await c.refreshAll();
                  } catch (e) {
                    setState(() => backupStatus = '$e');
                  }
                },
                child: const Text('Restore backup'),
              ),
            ],
          ),
          if (backupStatus != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(backupStatus!, key: const Key('backup-status')),
            ),
        ],
      ),
    );
  }
}
