import 'dart:async';
import 'dart:convert';
import 'dart:io';

class BackendHandle {
  BackendHandle({
    required this.baseUrl,
    required this.token,
    required this.process,
  });
  final String baseUrl;
  final String token;
  final Process process;
}

class BackendLauncher {
  Process? _process;

  Future<BackendHandle> start() async {
    final binary = findBackendBinary();
    final proc = await Process.start(
      binary,
      ['--parent-pid', '$pid', '--autostart=true'],
      environment: {
        ...Platform.environment,
        if (Platform.environment['APPDIR'] != null)
          'I2PD_DESKTOP_I2PD': '${Platform.environment['APPDIR']}/usr/bin/i2pd',
      },
    );
    _process = proc;
    proc.stderr.transform(utf8.decoder).listen((chunk) {
      stderr.write(chunk);
    });

    final ready = Completer<BackendHandle>();
    proc.stdout.transform(utf8.decoder).transform(const LineSplitter()).listen((
      line,
    ) {
      const prefix = 'I2PD_DESKTOP_READY ';
      if (line.startsWith(prefix) && !ready.isCompleted) {
        final json =
            jsonDecode(line.substring(prefix.length)) as Map<String, dynamic>;
        final addr = '${json['addr']}';
        ready.complete(
          BackendHandle(
            baseUrl: 'http://$addr',
            token: '${json['token']}',
            process: proc,
          ),
        );
      }
    });

    unawaited(
      proc.exitCode.then((code) {
        if (!ready.isCompleted) {
          if (code == 2) {
            ready.completeError(
              Exception(
                'I2P Desktop is already running. Close the other window or use the existing tray icon.',
              ),
            );
          } else {
            ready.completeError(
              Exception('backend exited before ready ($code)'),
            );
          }
        }
      }),
    );

    return ready.future.timeout(const Duration(seconds: 12));
  }

  Future<void> stop() async {
    final proc = _process;
    if (proc == null) return;
    proc.kill(ProcessSignal.sigterm);
    try {
      await proc.exitCode.timeout(const Duration(seconds: 10));
    } catch (_) {
      proc.kill(ProcessSignal.sigkill);
    }
    _process = null;
  }
}

String findBackendBinary() {
  final env = Platform.environment['I2PD_DESKTOP_BACKEND'];
  if (env != null && env.isNotEmpty && File(env).existsSync()) {
    return env;
  }
  final exeDir = File(Platform.resolvedExecutable).parent.path;
  final sibling = '$exeDir/i2pd-desktop-backend';
  if (File(sibling).existsSync()) return sibling;
  final appdir = Platform.environment['APPDIR'];
  if (appdir != null) {
    final bundled = '$appdir/usr/bin/i2pd-desktop-backend';
    if (File(bundled).existsSync()) return bundled;
  }
  final dev = '${Directory.current.path}/../backend/bin/i2pd-desktop-backend';
  if (File(dev).existsSync()) return File(dev).absolute.path;
  return 'i2pd-desktop-backend';
}
