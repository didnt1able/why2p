import 'dart:ui';

import 'package:material_ui/material_ui.dart';

import 'app_controller.dart';
import 'shell.dart';
import 'theme.dart';

enum PasswordStrength { empty, weak, fair, good, strong }

PasswordStrength scorePassword(String password) {
  if (password.isEmpty) return PasswordStrength.empty;
  var classes = 0;
  if (password.contains(RegExp(r'[a-z]'))) classes++;
  if (password.contains(RegExp(r'[A-Z]'))) classes++;
  if (password.contains(RegExp(r'[0-9]'))) classes++;
  if (password.contains(RegExp(r'[^A-Za-z0-9]'))) classes++;
  if (password.length < 8) return PasswordStrength.weak;
  if (password.length >= 12 && classes >= 3) return PasswordStrength.strong;
  if (password.length >= 10 && classes >= 2) return PasswordStrength.good;
  if (classes >= 2 || password.length >= 10) return PasswordStrength.fair;
  return PasswordStrength.weak;
}

String passwordStrengthLabel(PasswordStrength strength) {
  switch (strength) {
    case PasswordStrength.empty:
      return '';
    case PasswordStrength.weak:
      return 'Weak';
    case PasswordStrength.fair:
      return 'Fair';
    case PasswordStrength.good:
      return 'Good';
    case PasswordStrength.strong:
      return 'Strong';
  }
}

int passwordStrengthBars(PasswordStrength strength) {
  switch (strength) {
    case PasswordStrength.empty:
      return 0;
    case PasswordStrength.weak:
      return 1;
    case PasswordStrength.fair:
      return 2;
    case PasswordStrength.good:
      return 3;
    case PasswordStrength.strong:
      return 4;
  }
}

class SetupPage extends StatefulWidget {
  const SetupPage({super.key, required this.controller});
  final AppController controller;

  @override
  State<SetupPage> createState() => _SetupPageState();
}

class _SetupPageState extends State<SetupPage> {
  final password = TextEditingController();
  final confirm = TextEditingController();
  final preview = AppController(demo: true);
  bool hidePassword = true;
  bool hideConfirm = true;
  bool busy = false;
  String? error;

  @override
  void initState() {
    super.initState();
    preview.boot();
    preview.webMode = true;
    preview.authenticated = true;
    preview.themeMode = ThemeMode.dark;
    password.addListener(_onChanged);
    confirm.addListener(_onChanged);
  }

  @override
  void dispose() {
    password.dispose();
    confirm.dispose();
    preview.dispose();
    super.dispose();
  }

  void _onChanged() => setState(() {});

  bool get _longEnough => password.text.length >= 8;
  bool get _matches => confirm.text.isNotEmpty && password.text == confirm.text;
  bool get _canSubmit => _longEnough && _matches && !busy;

  Future<void> _submit() async {
    if (!_canSubmit) {
      setState(() {
        if (!_longEnough) {
          error = 'Password must be at least 8 characters';
        } else if (!_matches) {
          error = 'Passwords do not match';
        }
      });
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    final err = await widget.controller.completeSetup(
      password.text,
      confirm.text,
    );
    if (!mounted) return;
    setState(() {
      busy = false;
      error = err;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: AppTheme.dark(widget.controller.accent),
      child: Builder(builder: _buildSplash),
    );
  }

  Widget _buildSplash(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final strength = scorePassword(password.text);
    return Scaffold(
      body: Stack(
        fit: StackFit.expand,
        children: [
          IgnorePointer(
            child: ImageFiltered(
              imageFilter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
              child: AppShell(controller: preview),
            ),
          ),
          ColoredBox(color: Colors.black.withValues(alpha: 0.58)),
          Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: const Color(0xE6121A18),
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(
                      color: scheme.primary.withValues(alpha: 0.18),
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.45),
                        blurRadius: 40,
                        offset: const Offset(0, 18),
                      ),
                    ],
                  ),
                  child: Padding(
                    key: const Key('first-launch-card'),
                    padding: const EdgeInsets.fromLTRB(28, 26, 28, 22),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            CircleAvatar(
                              radius: 18,
                              backgroundColor: scheme.primary,
                              child: Icon(
                                Icons.shield,
                                size: 18,
                                color: scheme.onPrimary,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text.rich(
                                TextSpan(
                                  children: [
                                    TextSpan(
                                      text: 'I2P Desktop',
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleMedium
                                          ?.copyWith(
                                            fontWeight: FontWeight.w600,
                                          ),
                                    ),
                                    TextSpan(
                                      text: '  ·  WebUI',
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleMedium
                                          ?.copyWith(
                                            color: scheme.onSurfaceVariant,
                                          ),
                                    ),
                                  ],
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: scheme.primary.withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  width: 7,
                                  height: 7,
                                  decoration: BoxDecoration(
                                    color: scheme.primary,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  'First launch',
                                  style: Theme.of(context).textTheme.labelMedium
                                      ?.copyWith(color: scheme.primary),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 18),
                        Text(
                          'Welcome — set your password',
                          style: Theme.of(context).textTheme.headlineSmall
                              ?.copyWith(fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Your dashboard is ready behind this screen. Create a password to unlock the WebUI on this server.',
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(color: scheme.onSurfaceVariant),
                        ),
                        const SizedBox(height: 22),
                        TextField(
                          key: const Key('first-launch-password'),
                          controller: password,
                          obscureText: hidePassword,
                          autofocus: true,
                          onSubmitted: (_) => _submit(),
                          decoration: InputDecoration(
                            labelText: 'New password',
                            filled: true,
                            fillColor: scheme.surfaceContainerHighest
                                .withValues(alpha: 0.55),
                            prefixIcon: const Icon(Icons.lock_outline),
                            suffixIcon: IconButton(
                              key: const Key('first-launch-password-toggle'),
                              onPressed: () =>
                                  setState(() => hidePassword = !hidePassword),
                              icon: Icon(
                                hidePassword
                                    ? Icons.visibility_off_outlined
                                    : Icons.visibility_outlined,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                        _StrengthMeter(strength: strength),
                        const SizedBox(height: 14),
                        TextField(
                          key: const Key('first-launch-confirm'),
                          controller: confirm,
                          obscureText: hideConfirm,
                          onSubmitted: (_) => _submit(),
                          decoration: InputDecoration(
                            labelText: 'Confirm password',
                            filled: true,
                            fillColor: scheme.surfaceContainerHighest
                                .withValues(alpha: 0.55),
                            prefixIcon: const Icon(Icons.lock_outline),
                            suffixIcon: IconButton(
                              key: const Key('first-launch-confirm-toggle'),
                              onPressed: () =>
                                  setState(() => hideConfirm = !hideConfirm),
                              icon: Icon(
                                hideConfirm
                                    ? Icons.visibility_off_outlined
                                    : Icons.visibility_outlined,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        SizedBox(
                          height: 20,
                          child: confirm.text.isEmpty
                              ? const SizedBox.shrink()
                              : Row(
                                  children: [
                                    Icon(
                                      _matches ? Icons.check : Icons.close,
                                      size: 16,
                                      color: _matches
                                          ? scheme.primary
                                          : scheme.error,
                                    ),
                                    const SizedBox(width: 6),
                                    Text(
                                      _matches
                                          ? 'Passwords match'
                                          : 'Passwords do not match',
                                      key: Key(
                                        _matches
                                            ? 'first-launch-match'
                                            : 'first-launch-mismatch',
                                      ),
                                      style: TextStyle(
                                        color: _matches
                                            ? scheme.primary
                                            : scheme.error,
                                      ),
                                    ),
                                  ],
                                ),
                        ),
                        if (error != null) ...[
                          const SizedBox(height: 10),
                          Text(
                            error!,
                            key: const Key('first-launch-error'),
                            style: TextStyle(color: scheme.error),
                          ),
                        ],
                        const SizedBox(height: 18),
                        FilledButton.icon(
                          key: const Key('first-launch-submit'),
                          onPressed: busy ? null : _submit,
                          style: FilledButton.styleFrom(
                            minimumSize: const Size.fromHeight(48),
                            shape: const StadiumBorder(),
                          ),
                          iconAlignment: IconAlignment.end,
                          icon: busy
                              ? const SizedBox.shrink()
                              : const Icon(Icons.arrow_forward, size: 18),
                          label: Text(
                            busy
                                ? 'Saving password…'
                                : 'Set Password & Open Dashboard',
                          ),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'Only a hash is stored in /data',
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(color: scheme.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _StrengthMeter extends StatelessWidget {
  const _StrengthMeter({required this.strength});
  final PasswordStrength strength;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final filled = passwordStrengthBars(strength);
    final label = passwordStrengthLabel(strength);
    return Row(
      children: [
        for (var i = 0; i < 4; i++) ...[
          if (i > 0) const SizedBox(width: 6),
          Expanded(
            child: Container(
              key: Key('first-launch-strength-bar-$i'),
              height: 5,
              decoration: BoxDecoration(
                color: i < filled
                    ? scheme.primary
                    : scheme.onSurface.withValues(alpha: 0.22),
                borderRadius: BorderRadius.circular(99),
              ),
            ),
          ),
        ],
        const SizedBox(width: 10),
        SizedBox(
          width: 52,
          child: Text(
            label,
            key: const Key('first-launch-strength'),
            textAlign: TextAlign.right,
            style: Theme.of(context).textTheme.labelMedium
                ?.copyWith(color: scheme.primary),
          ),
        ),
      ],
    );
  }
}
